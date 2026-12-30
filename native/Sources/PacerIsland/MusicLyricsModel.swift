import AppKit
import ApplicationServices
import Carbon
import Combine
import CoreAudio
import Foundation
import PacerCore
import SQLite3

// MARK: - LRC & YRC Parsing

struct LyricWord: Codable, Equatable, Sendable {
    let start: TimeInterval
    let duration: TimeInterval
    let text: String
}

struct LyricLine: Codable, Equatable, Identifiable, Sendable {
    let time: TimeInterval
    let endTime: TimeInterval?
    let text: String
    let translation: String?
    let words: [LyricWord]?
    var id: TimeInterval { time }

    init(
        time: TimeInterval,
        text: String,
        translation: String? = nil,
        endTime: TimeInterval? = nil,
        words: [LyricWord]? = nil
    ) {
        self.time = time
        self.endTime = endTime
        self.text = text
        self.translation = translation
        self.words = words
    }
}

enum LRCParser {
    private static let tagRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
    private static let yrcLineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\]([\s\S]*)$"#)
    private static let yrcWordTagRegex = try! NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)"#)

    static func parse(lrc: String, translation: String? = nil, yrc: String? = nil) -> [LyricLine] {
        let translated = (translation.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : parseSingle($0) }) ?? []

        if let yrc, !yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let yrcLines = parseYRC(yrc, translated: translated)
            if !yrcLines.isEmpty {
                return yrcLines
            }
        }

        let primary = parseSingle(lrc)
        guard !primary.isEmpty else { return [] }
        guard !translated.isEmpty else {
            return primary.map { LyricLine(time: $0.time, text: $0.text, translation: nil) }
        }
        return primary.map { entry in
            let match = translated.first { abs($0.time - entry.time) <= 0.35 && !$0.text.isEmpty }
            return LyricLine(time: entry.time, text: entry.text, translation: match?.text)
        }
    }

    private static func parseYRC(
        _ raw: String,
        translated: [(time: TimeInterval, text: String)]
    ) -> [LyricLine] {
        var result: [LyricLine] = []
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for rawLine in lines {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)
            guard trimmedLine.hasPrefix("[") else { continue }
            let ns = trimmedLine as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            guard let lineMatch = yrcLineRegex.firstMatch(in: trimmedLine, range: fullRange),
                  let startMs = Double(ns.substring(with: lineMatch.range(at: 1))),
                  let durMs = Double(ns.substring(with: lineMatch.range(at: 2))) else {
                continue
            }
            let body = ns.substring(with: lineMatch.range(at: 3))
            let bodyNS = body as NSString
            let tagMatches = yrcWordTagRegex.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
            guard !tagMatches.isEmpty else { continue }

            var words: [LyricWord] = []
            words.reserveCapacity(tagMatches.count)
            for idx in tagMatches.indices {
                let tag = tagMatches[idx]
                guard let wStartMs = Double(bodyNS.substring(with: tag.range(at: 1))),
                      let wDurMs = Double(bodyNS.substring(with: tag.range(at: 2))) else {
                    continue
                }
                let textStart = tag.range.location + tag.range.length
                let textEnd = (idx + 1 < tagMatches.count) ? tagMatches[idx + 1].range.location : bodyNS.length
                guard textEnd > textStart else { continue }
                let fragment = bodyNS.substring(with: NSRange(location: textStart, length: textEnd - textStart))
                guard !fragment.isEmpty else { continue }
                words.append(LyricWord(
                    start: wStartMs / 1000.0,
                    duration: max(0, wDurMs / 1000.0),
                    text: fragment
                ))
            }

            while let first = words.first, first.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                words.removeFirst()
            }
            while let last = words.last, last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                words.removeLast()
            }
            let joined = words.map(\.text).joined()
            guard !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

            let startSec = startMs / 1000.0
            let endSec = durMs > 0 ? (startMs + durMs) / 1000.0 : nil
            let trans = translated.first { abs($0.time - startSec) <= 0.45 && !$0.text.isEmpty }?.text
            result.append(LyricLine(
                time: startSec,
                text: joined,
                translation: trans,
                endTime: endSec,
                words: words
            ))
        }
        return result.sorted { $0.time < $1.time }
    }

    private static let offsetRegex = try! NSRegularExpression(pattern: #"^\[offset:\s*(-?\d+)\s*\]$"#, options: [.caseInsensitive])

    private static func parseSingle(_ raw: String) -> [(time: TimeInterval, text: String)] {
        var result: [(time: TimeInterval, text: String)] = []
        var offsetSeconds: TimeInterval = 0
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let tns = trimmed as NSString
                if let offsetMatch = offsetRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: tns.length)),
                   let offsetMs = Double(tns.substring(with: offsetMatch.range(at: 1))) {
                    offsetSeconds = offsetMs / 1000.0
                    continue
                }
            }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            let matches = tagRegex.matches(in: line, range: range)
            guard !matches.isEmpty else { continue }
            guard let lastEnd = matches.last.map({ $0.range.location + $0.range.length }) else { continue }
            let text = ns.substring(from: lastEnd).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            // Skip metadata credits like "作词 : ..." only if timestamp is negative; keep normal lines.
            for match in matches {
                let minStr = ns.substring(with: match.range(at: 1))
                let secStr = ns.substring(with: match.range(at: 2))
                let fracRange = match.range(at: 3)
                guard let minutes = Double(minStr), let seconds = Double(secStr) else { continue }
                var fraction = 0.0
                if fracRange.location != NSNotFound {
                    let fracStr = ns.substring(with: fracRange)
                    if let val = Double(fracStr) {
                        let divisor: Double = fracStr.count == 1 ? 10 : fracStr.count == 2 ? 100 : 1000
                        fraction = val / divisor
                    }
                }
                let time = max(0, minutes * 60 + seconds + fraction + offsetSeconds)
                result.append((time, text))
            }
        }
        return result.sorted { $0.time < $1.time }
    }

    /// Binary-search active lyric index for a playback timestamp.
    static func activeIndex(in lines: [LyricLine], at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        let adjusted = max(0, time)
        var low = 0
        var high = lines.count - 1
        var answer: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= adjusted {
                answer = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return answer
    }
}

// MARK: - Player Filter & Track Model

enum MusicPlayerFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case musicApps
    case neteaseOnly
    case allMedia

    var id: String { rawValue }

    var label: String {
        switch self {
        case .musicApps: L10n.text("widgets.music.filter.music_apps")
        case .neteaseOnly: L10n.text("widgets.music.filter.netease_only")
        case .allMedia: L10n.text("widgets.music.filter.all_media")
        }
    }

    static let knownMusicBundleIDs: Set<String> = [
        "com.netease.163music",
        "com.apple.Music",
        "com.spotify.client",
        "com.tencent.QQMusicMac",
        "com.kugou.mac",
        "com.luna.music",
        "com.qier222.YesPlayMusic",
        "com.apple.iTunes",
        "org.videolan.vlc",
        "com.colliderli.iina"
    ]

    func allows(bundleIdentifier: String?) -> Bool {
        guard let bundle = bundleIdentifier?.lowercased(), !bundle.isEmpty else {
            return self == .allMedia
        }
        switch self {
        case .neteaseOnly:
            return bundle == "com.netease.163music"
        case .musicApps:
            return Self.knownMusicBundleIDs.contains { $0.lowercased() == bundle }
        case .allMedia:
            return true
        }
    }
}

struct NowPlayingTrack: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    var bundleIdentifier: String
    var appName: String
    var isPlaying: Bool
    var elapsedTime: TimeInterval
    var duration: TimeInterval
    var artworkURL: URL?
    var artworkData: Data?
    var fallbackLyric: String?
    var fallbackLyricCandidates: [String] = []
    var sampledAt: Date
    var neteaseSongID: String? = nil

    var trackKey: String {
        let bundle = bundleIdentifier.lowercased()
        if bundle == "com.netease.163music", let neteaseSongID, !neteaseSongID.isEmpty {
            return "ne:\(neteaseSongID)|\(title.lowercased())|\(artist.lowercased())"
        }
        return "\(bundle)|\(title.lowercased())|\(artist.lowercased())"
    }

    var displaySubtitle: String {
        if !artist.isEmpty && !album.isEmpty {
            return "\(artist) · \(album)"
        }
        return artist.isEmpty ? album : artist
    }
}

struct FetchedLyricsResult: Codable, Equatable, Sendable {
    let lines: [LyricLine]
    let source: String
    let artworkURL: String?
    let matchedDuration: TimeInterval?
}

// MARK: - Lyrics Fetcher (NetEase Cloud Music -> LRCLIB + Disk Cache)

actor LyricsFetcher {
    private let session: URLSession
    private let cacheDirectory: URL
    private var memoryCache: [String: FetchedLyricsResult] = [:]

    init(cacheDirectory: URL? = nil, session: URLSession? = nil) {
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.cacheDirectory = appSupport.appendingPathComponent("CodexPacerIsland/LyricsCache", isDirectory: true)
        }
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 12
            self.session = URLSession(configuration: config)
        }
    }

    func fetch(
        title: String,
        artist: String,
        duration: TimeInterval,
        bundleIdentifier: String = "",
        neteaseSongID: String? = nil
    ) async -> FetchedLyricsResult? {
        let bundle = bundleIdentifier.lowercased()
        let isNetEase = bundle == "com.netease.163music"
        let isQQMusic = bundle == "com.tencent.qqmusicmac"
        let cleanSongID = isNetEase ? neteaseSongID?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let key = cacheKey(title: title, artist: artist, isQQMusic: isQQMusic, neteaseSongID: cleanSongID)
        if let cached = memoryCache[key] { return cached }
        if let disk = loadFromDisk(key: key) {
            memoryCache[key] = disk
            return disk
        }

        // 1. Direct lyric fetch by exact NetEase songID when playing from NetEase Cloud Music
        if let songID = cleanSongID, !songID.isEmpty {
            if let direct = await fetchNetEaseLyricsByID(
                songID: songID,
                artworkURL: nil,
                matchedDuration: duration > 0 ? duration : nil
            ), !direct.lines.isEmpty {
                memoryCache[key] = direct
                saveToDisk(direct, key: key)
                return direct
            }
        }

        // 2. When playing from QQ Music, prefer QQ Music's own lyric API first so
        //    QQ-exclusive tracks and audio master offsets match accurately.
        if isQQMusic {
            if let qq = await fetchFromQQMusic(title: title, artist: artist, duration: duration), !qq.lines.isEmpty {
                memoryCache[key] = qq
                saveToDisk(qq, key: key)
                return qq
            }
        }

        // 3. NetEase Cloud Music search API (best Chinese/CJK/word-by-word YRC coverage + album art)
        let netease = await fetchFromNetEase(title: title, artist: artist, duration: duration)
        if let netease, !netease.lines.isEmpty {
            memoryCache[key] = netease
            saveToDisk(netease, key: key)
            return netease
        }

        // 4. QQ Music fallback for non-QQ players (covers QQ-exclusive tracks in other players)
        if !isQQMusic {
            if let qq = await fetchFromQQMusic(title: title, artist: artist, duration: duration), !qq.lines.isEmpty {
                let merged = FetchedLyricsResult(
                    lines: qq.lines,
                    source: qq.source,
                    artworkURL: netease?.artworkURL,
                    matchedDuration: qq.matchedDuration ?? netease?.matchedDuration
                )
                memoryCache[key] = merged
                saveToDisk(merged, key: key)
                return merged
            }
        }

        // 5. Fallback to LRCLIB
        if let lrclib = await fetchFromLRCLIB(title: title, artist: artist, duration: duration) {
            let merged = FetchedLyricsResult(
                lines: lrclib.lines,
                source: lrclib.source,
                artworkURL: lrclib.artworkURL ?? netease?.artworkURL,
                matchedDuration: lrclib.matchedDuration ?? netease?.matchedDuration
            )
            memoryCache[key] = merged
            saveToDisk(merged, key: key)
            return merged
        }

        if let netease {
            memoryCache[key] = netease
            saveToDisk(netease, key: key)
            return netease
        }

        return nil
    }

    func clearCache() {
        memoryCache.removeAll()
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    private func cacheKey(title: String, artist: String, isQQMusic: Bool, neteaseSongID: String?) -> String {
        let idPrefix: String
        if let neteaseSongID, !neteaseSongID.isEmpty {
            idPrefix = "yrc1_id_\(neteaseSongID)_"
        } else if isQQMusic {
            idPrefix = "qq1_"
        } else {
            idPrefix = "yrc1_"
        }
        let raw = "\(idPrefix)\(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))_\(artist.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))"
        let safe = raw.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        let hash = raw.utf8.reduce(UInt64(5381)) { ($0 &<< 5) &+ $0 &+ UInt64($1) }
        return "\(String(safe.prefix(48)))_\(String(hash, radix: 16)).json"
    }

    private func loadFromDisk(key: String) -> FetchedLyricsResult? {
        let url = cacheDirectory.appendingPathComponent(key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(FetchedLyricsResult.self, from: data)
    }

    private func saveToDisk(_ result: FetchedLyricsResult, key: String) {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let url = cacheDirectory.appendingPathComponent(key)
        if let data = try? JSONEncoder().encode(result) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func fetchNetEaseLyricsByID(
        songID: String,
        artworkURL: String?,
        matchedDuration: TimeInterval?
    ) async -> FetchedLyricsResult? {
        var lyricComponents = URLComponents(string: "https://music.163.com/api/song/lyric")
        lyricComponents?.queryItems = [
            URLQueryItem(name: "id", value: songID),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "tv", value: "1"),
            URLQueryItem(name: "yv", value: "1")
        ]
        guard let lyricURL = lyricComponents?.url else { return nil }
        var lyricReq = URLRequest(url: lyricURL)
        lyricReq.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        lyricReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        guard let (lyricData, lyricResp) = try? await session.data(for: lyricReq),
              (lyricResp as? HTTPURLResponse)?.statusCode == 200,
              let lyricJSON = try? JSONSerialization.jsonObject(with: lyricData) as? [String: Any] else {
            if let artworkURL {
                return FetchedLyricsResult(lines: [], source: "netease", artworkURL: artworkURL, matchedDuration: matchedDuration)
            }
            return nil
        }

        let lrcText = (lyricJSON["lrc"] as? [String: Any])?["lyric"] as? String ?? ""
        let yrcText = (lyricJSON["yrc"] as? [String: Any])?["lyric"] as? String
        let tlyricText = (lyricJSON["tlyric"] as? [String: Any])?["lyric"] as? String
        let parsed = LRCParser.parse(lrc: lrcText, translation: tlyricText, yrc: yrcText)
        let source = parsed.contains(where: { $0.words?.isEmpty == false }) ? "netease-yrc" : "netease"
        if parsed.isEmpty && artworkURL == nil { return nil }
        return FetchedLyricsResult(lines: parsed, source: source, artworkURL: artworkURL, matchedDuration: matchedDuration)
    }

    private func fetchFromNetEase(title: String, artist: String, duration: TimeInterval) async -> FetchedLyricsResult? {
        let query = artist.isEmpty ? title : "\(title) \(artist)"
        var components = URLComponents(string: "https://music.163.com/api/search/get/web")
        components?.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "6")
        ]
        guard let searchURL = components?.url else { return nil }
        var searchReq = URLRequest(url: searchURL)
        searchReq.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        searchReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        guard let (searchData, response) = try? await session.data(for: searchReq),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: searchData) as? [String: Any],
              let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]], !songs.isEmpty else {
            return nil
        }

        let normalizedTitle = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedArtist = artist.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        let bestSong = songs.max { a, b in
            scoreNetEaseSong(a, title: normalizedTitle, artist: normalizedArtist, duration: duration)
                < scoreNetEaseSong(b, title: normalizedTitle, artist: normalizedArtist, duration: duration)
        } ?? songs[0]

        guard let songID = bestSong["id"] as? Int else { return nil }
        let matchedDuration = (bestSong["duration"] as? Double).map { $0 / 1000.0 }
        let album = bestSong["album"] as? [String: Any]
        var artworkURL = (album?["picUrl"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
        if artworkURL == nil, let artists = bestSong["artists"] as? [[String: Any]] {
            artworkURL = (artists.first?["img1v1Url"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
        }

        return await fetchNetEaseLyricsByID(
            songID: String(songID),
            artworkURL: artworkURL,
            matchedDuration: matchedDuration
        )
    }

    private func scoreNetEaseSong(_ song: [String: Any], title: String, artist: String, duration: TimeInterval) -> Int {
        var score = 0
        let name = (song["name"] as? String ?? "").lowercased()
        if name == title { score += 50 }
        else if name.contains(title) || title.contains(name) { score += 25 }

        let artists = (song["artists"] as? [[String: Any]] ?? [])
            .compactMap { ($0["name"] as? String)?.lowercased() }
        if !artist.isEmpty {
            if artists.contains(where: { $0 == artist || artist.contains($0) || $0.contains(artist) }) {
                score += 40
            }
        }
        if duration > 5, let songMs = song["duration"] as? Double {
            let diff = abs(songMs / 1000.0 - duration)
            if diff <= 3 { score += 20 }
            else if diff <= 8 { score += 10 }
        }
        return score
    }

    private func fetchFromQQMusic(title: String, artist: String, duration: TimeInterval) async -> FetchedLyricsResult? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

        let queries = cleanArtist.isEmpty ? [cleanTitle] : ["\(cleanTitle) \(cleanArtist)", cleanTitle]
        var items: [[String: Any]] = []
        for query in queries {
            var components = URLComponents(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg")
            components?.queryItems = [
                URLQueryItem(name: "format", value: "json"),
                URLQueryItem(name: "inCharset", value: "utf8"),
                URLQueryItem(name: "outCharset", value: "utf-8"),
                URLQueryItem(name: "key", value: query)
            ]
            guard let searchURL = components?.url else { continue }
            var req = URLRequest(url: searchURL)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
            req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")

            guard let (data, resp) = try? await session.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = json["data"] as? [String: Any],
                  let song = payload["song"] as? [String: Any],
                  let list = song["itemlist"] as? [[String: Any]], !list.isEmpty else {
                continue
            }
            items = list
            break
        }
        guard !items.isEmpty else { return nil }

        let normalizedTitle = cleanTitle.lowercased()
        let normalizedArtist = cleanArtist.lowercased()
        let best = items.max { a, b in
            scoreQQSong(a, title: normalizedTitle, artist: normalizedArtist)
                < scoreQQSong(b, title: normalizedTitle, artist: normalizedArtist)
        } ?? items[0]

        guard let songMid = (best["mid"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !songMid.isEmpty else {
            return nil
        }

        var lyricComponents = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")
        lyricComponents?.queryItems = [
            URLQueryItem(name: "songmid", value: songMid),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1")
        ]
        guard let lyricURL = lyricComponents?.url else { return nil }
        var lyricReq = URLRequest(url: lyricURL)
        lyricReq.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        lyricReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")

        guard let (lyricData, lyricResp) = try? await session.data(for: lyricReq),
              (lyricResp as? HTTPURLResponse)?.statusCode == 200,
              let lyricJSON = try? JSONSerialization.jsonObject(with: lyricData) as? [String: Any] else {
            return nil
        }

        let rawLrc = decodeHTMLEntities(lyricJSON["lyric"] as? String ?? "")
        let rawTrans = decodeHTMLEntities(lyricJSON["trans"] as? String ?? "")
        let parsed = LRCParser.parse(lrc: rawLrc, translation: rawTrans.isEmpty ? nil : rawTrans)
        guard !parsed.isEmpty else { return nil }
        return FetchedLyricsResult(
            lines: parsed,
            source: "qqmusic",
            artworkURL: nil,
            matchedDuration: duration > 0 ? duration : nil
        )
    }

    private func scoreQQSong(_ song: [String: Any], title: String, artist: String) -> Int {
        var score = 0
        let name = (song["name"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if name == title { score += 50 }
        else if !title.isEmpty && (name.contains(title) || title.contains(name)) { score += 25 }

        let singer = (song["singer"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty && !singer.isEmpty {
            if singer == artist { score += 45 }
            else if singer.contains(artist) || artist.contains(singer) { score += 35 }
            else {
                let targetParts = artist.components(separatedBy: CharacterSet(charactersIn: "/,&·")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if targetParts.contains(where: { singer.contains($0) }) { score += 25 }
            }
        }
        return score
    }

    private func decodeHTMLEntities(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var s = raw
        let replacements: [(String, String)] = [
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&#039;", "'"),
            ("&quot;", "\""),
            ("&#34;", "\""),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", " "),
            ("&amp;", "&")
        ]
        for (entity, value) in replacements {
            s = s.replacingOccurrences(of: entity, with: value)
        }
        return s
    }

    private func fetchFromLRCLIB(title: String, artist: String, duration: TimeInterval) async -> FetchedLyricsResult? {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        components?.queryItems = items
        guard let url = components?.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("CodexPacer/1.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !entries.isEmpty else {
            return nil
        }

        let candidate = entries.first { ($0["syncedLyrics"] as? String)?.isEmpty == false }
        guard let synced = candidate?["syncedLyrics"] as? String else { return nil }
        let parsed = LRCParser.parse(lrc: synced)
        guard !parsed.isEmpty else { return nil }
        let matchedDuration = candidate?["duration"] as? Double
        return FetchedLyricsResult(lines: parsed, source: "lrclib", artworkURL: nil, matchedDuration: matchedDuration)
    }
}

// MARK: - CoreAudio Active Output Detection (macOS 14.2+)

enum CoreAudioOutputDetector {
    /// Returns lowercased bundle identifiers of processes currently outputting audio.
    static func activeOutputBundleIDs() -> Set<String> {
        guard #available(macOS 14.2, *) else { return [] }

        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        var listAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObject, &listAddress, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.stride
        guard count > 0 else { return [] }

        var processIDs = [AudioObjectID](repeating: 0, count: count)
        let listStatus = processIDs.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else { return kAudioHardwareUnspecifiedError }
            return AudioObjectGetPropertyData(systemObject, &listAddress, 0, nil, &dataSize, baseAddress)
        }
        guard listStatus == noErr else { return [] }

        let actualCount = min(count, Int(dataSize) / MemoryLayout<AudioObjectID>.stride)
        var activeBundles: Set<String> = []

        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var bundleAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        for index in 0..<actualCount {
            let objectID = processIDs[index]
            var isRunning: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            let runStatus = AudioObjectGetPropertyData(
                objectID,
                &runningAddress,
                0,
                nil,
                &runningSize,
                &isRunning
            )
            guard runStatus == noErr, isRunning != 0 else { continue }

            var cfBundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let bundleStatus = AudioObjectGetPropertyData(
                objectID,
                &bundleAddress,
                0,
                nil,
                &bundleSize,
                &cfBundle
            )
            if bundleStatus == noErr, let cfStr = cfBundle?.takeRetainedValue() {
                let bundleID = (cfStr as String).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !bundleID.isEmpty {
                    activeBundles.insert(bundleID)
                }
            }
        }

        return activeBundles
    }
}

// MARK: - NetEase Local SQLite Reader

struct NetEaseTrackRecord: Sendable {
    let songID: String
    let title: String
    let artist: String
    let album: String
    let artworkURL: URL?
    let duration: TimeInterval?
    let playtime: Date?
}

enum NetEaseLocalStoreReader {
    private static var baseDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.netease.163music", isDirectory: true)
    }

    private static var databaseURL: URL {
        baseDirectory.appendingPathComponent("Documents/storage/sqlite_storage.sqlite3", isDirectory: false)
    }

    private static var onlinePlayCacheDirectory: URL {
        baseDirectory.appendingPathComponent("Caches/online_play_cache", isDirectory: true)
    }

    static func readLatestTrack() -> NetEaseTrackRecord? {
        let dbPath = databaseURL.path
        guard FileManager.default.fileExists(atPath: dbPath) else { return nil }

        var db: OpaquePointer?
        let openFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let openStatus = sqlite3_open_v2(dbPath, &db, openFlags, nil)
        guard openStatus == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)

        // 1. Primary authoritative source: historyTracks ordered by most recent playtime
        if let historyRecord = queryLatestHistoryTrack(db: db) {
            return historyRecord
        }

        // 2. Fallback only when historyTracks is empty: recent online_play_cache -> dbTrack
        if let cachedSongID = latestCachedSongID(within: 30),
           let fallbackRecord = queryDBTrack(db: db, songID: cachedSongID) {
            return fallbackRecord
        }

        return nil
    }

    private static func queryLatestHistoryTrack(db: OpaquePointer) -> NetEaseTrackRecord? {
        var stmt: OpaquePointer?
        let sql = "SELECT playtime, id, jsonStr FROM historyTracks ORDER BY playtime DESC LIMIT 1"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

        let rawPlaytime = sqlite3_column_int64(stmt, 0)
        let rowID = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
        guard let jsonPtr = sqlite3_column_text(stmt, 2) else { return nil }
        let jsonStr = String(cString: jsonPtr)

        return parseTrackJSON(
            jsonStr,
            fallbackID: rowID,
            fallbackPlaytime: dateFromTimestamp(rawPlaytime)
        )
    }

    private static func queryDBTrack(db: OpaquePointer, songID: String) -> NetEaseTrackRecord? {
        var stmt: OpaquePointer?
        let sql = "SELECT jsonStr FROM dbTrack WHERE id = ? LIMIT 1"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }

        return songID.withCString { cStr -> NetEaseTrackRecord? in
            defer { sqlite3_clear_bindings(stmt) }
            guard sqlite3_bind_text(stmt, 1, cStr, -1, nil) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_ROW,
                  let jsonPtr = sqlite3_column_text(stmt, 0) else {
                return nil
            }
            let jsonStr = String(cString: jsonPtr)
            return parseTrackJSON(jsonStr, fallbackID: songID, fallbackPlaytime: nil)
        }
    }

    private static func latestCachedSongID(within seconds: TimeInterval) -> String? {
        let cacheDir = onlinePlayCacheDirectory
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: cacheDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let cutoff = Date().addingTimeInterval(-seconds)
        var bestID: String?
        var bestDate = Date.distantPast

        for url in items {
            let name = url.lastPathComponent
            guard name.hasSuffix(".uc!") || name.hasSuffix(".info") else { continue }
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let mtime = values.contentModificationDate,
                  mtime >= cutoff,
                  mtime > bestDate else { continue }
            guard let sepRange = name.range(of: "-_-_") else { continue }
            let songID = String(name[..<sepRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !songID.isEmpty, songID.allSatisfy(\.isNumber) else { continue }
            bestDate = mtime
            bestID = songID
        }

        return bestID
    }

    private static func parseTrackJSON(
        _ jsonStr: String,
        fallbackID: String,
        fallbackPlaytime: Date?
    ) -> NetEaseTrackRecord? {
        guard let data = jsonStr.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let rawTitle = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawTitle.isEmpty else { return nil }

        let songID: String
        if let strID = json["id"] as? String, !strID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            songID = strID.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let numID = json["id"] as? NSNumber {
            songID = numID.stringValue
        } else {
            songID = fallbackID.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let artistEntries = (json["artists"] as? [[String: Any]]) ?? (json["ar"] as? [[String: Any]]) ?? []
        let artist = artistEntries
            .compactMap { ($0["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " / ")

        let albumDict = (json["album"] as? [String: Any]) ?? (json["al"] as? [String: Any])
        let album = (albumDict?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let rawPicURL = (albumDict?["picUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let artworkURL: URL? = rawPicURL.flatMap { raw -> URL? in
            guard !raw.isEmpty else { return nil }
            let upgraded = raw.hasPrefix("http://") ? "https://" + raw.dropFirst("http://".count) : raw
            return URL(string: upgraded)
        }

        let duration: TimeInterval?
        if let durNum = (json["duration"] as? NSNumber) ?? (json["dt"] as? NSNumber) {
            let ms = durNum.doubleValue
            duration = ms > 0 ? ms / 1000.0 : nil
        } else {
            duration = nil
        }

        let playtime: Date?
        if let fallbackPlaytime {
            playtime = fallbackPlaytime
        } else if let ptNum = json["playtime"] as? NSNumber {
            playtime = dateFromTimestamp(ptNum.int64Value)
        } else {
            playtime = nil
        }

        return NetEaseTrackRecord(
            songID: songID,
            title: rawTitle,
            artist: artist,
            album: album,
            artworkURL: artworkURL,
            duration: duration,
            playtime: playtime
        )
    }

    private static func dateFromTimestamp(_ value: Int64) -> Date? {
        guard value > 0 else { return nil }
        let seconds: TimeInterval = value > 10_000_000_000 ? Double(value) / 1000.0 : Double(value)
        return Date(timeIntervalSince1970: seconds)
    }
}

// MARK: - Media Detection Backends

struct MediaSnapshot: Sendable {
    var title: String
    var artist: String
    var album: String
    var bundleIdentifier: String
    var appName: String
    var isPlaying: Bool
    var elapsedTime: TimeInterval?
    var duration: TimeInterval?
    var artworkURL: URL?
    var artworkData: Data?
    var fallbackLyric: String?
    var fallbackLyricCandidates: [String] = []
    var neteaseSongID: String? = nil
    var isElapsedEstimated: Bool = false
    var skipLatencyCompensation: Bool = false
    var trackPlaytime: Date? = nil
}

enum MediaDetector {
    private static let clockTimeRegex = try! NSRegularExpression(pattern: #"(?<!\d)(\d{1,2}:\d{2}(?::\d{2})?)(?!\d)"#)
    /// Detect currently playing or paused music across supported macOS sources.
    static func poll(filter: MusicPlayerFilter, hasAccessibility: Bool) -> MediaSnapshot? {
        // 1. Optional `media-control` CLI if the user installed it via Homebrew (supports all players on macOS 15.4+)
        if let mc = pollMediaControlCLI(), filter.allows(bundleIdentifier: mc.bundleIdentifier) {
            return mc
        }

        // 2. Direct MediaRemote framework (works natively on macOS 14 - 15.3)
        if let mr = pollMediaRemoteDirect(), filter.allows(bundleIdentifier: mr.bundleIdentifier) {
            return mr
        }

        let runningApps = NSWorkspace.shared.runningApplications
        let runningByBundle = Dictionary(
            runningApps.compactMap { app -> (String, NSRunningApplication)? in
                guard let id = app.bundleIdentifier else { return nil }
                return (id.lowercased(), app)
            },
            uniquingKeysWith: { first, _ in first }
        )
        let activeAudioBundles = CoreAudioOutputDetector.activeOutputBundleIDs()

        // 3. NetEase Cloud Music (com.netease.163music) via CoreAudio + Local SQLite + Accessibility
        if let neteaseApp = runningByBundle["com.netease.163music"],
           filter.allows(bundleIdentifier: "com.netease.163music") {
            let isOutputtingAudio = activeAudioBundles.contains {
                $0 == "com.netease.163music" || $0.hasPrefix("com.netease.163music.")
            }
            if let snapshot = pollNetEaseMusic(
                app: neteaseApp,
                hasAccessibility: hasAccessibility,
                isOutputtingAudio: isOutputtingAudio
            ) {
                if snapshot.isPlaying { return snapshot }
                // Keep as fallback if no other player is actively playing
                if let other = pollScriptablePlayers(runningByBundle: runningByBundle, filter: filter), other.isPlaying {
                    return other
                }
                return snapshot
            }
        }

        // 4. Apple Music & Spotify via official AppleScript
        if let scriptable = pollScriptablePlayers(runningByBundle: runningByBundle, filter: filter) {
            return scriptable
        }

        // 5. QQ Music fallback via window title / CoreAudio / Accessibility
        if let qqApp = runningByBundle["com.tencent.qqmusicmac"],
           filter.allows(bundleIdentifier: "com.tencent.QQMusicMac") {
            let isOutputtingAudio = activeAudioBundles.contains {
                $0 == "com.tencent.qqmusicmac" || $0.hasPrefix("com.tencent.qqmusicmac.")
            }
            if let snapshot = pollGenericWindowMusic(
                app: qqApp,
                appName: "QQ音乐",
                bundleID: "com.tencent.QQMusicMac",
                hasAccessibility: hasAccessibility,
                isOutputtingAudio: isOutputtingAudio
            ) {
                return snapshot
            }
        }

        return nil
    }

    // MARK: Optional media-control CLI

    private static var mediaControlPath: String? {
        for path in ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"] {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    private static func runMediaControl(path: String, arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        defer {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
        }
        do {
            try process.run()
        } catch { return nil }
        try? pipe.fileHandleForWriting.close()
        // Read stdout before waitUntilExit to avoid deadlocking if artworkData exceeds the pipe buffer.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty else { return nil }
        return data
    }

    private static func parseMediaControlTimestamp(_ json: [String: Any]) -> Date? {
        if let micros = (json["timestampEpochMicros"] as? NSNumber)?.doubleValue, micros > 0 {
            return Date(timeIntervalSince1970: micros / 1_000_000.0)
        }
        if let numeric = (json["timestamp"] as? NSNumber)?.doubleValue, numeric > 0 {
            if numeric >= 1e14 {
                return Date(timeIntervalSince1970: numeric / 1_000_000.0)
            } else if numeric >= 1e11 {
                return Date(timeIntervalSince1970: numeric / 1_000.0)
            } else {
                return Date(timeIntervalSince1970: numeric)
            }
        }
        if let rawStr = json["timestamp"] as? String {
            let trimmed = rawStr.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: trimmed) { return d }

            let isoPlain = ISO8601DateFormatter()
            isoPlain.formatOptions = [.withInternetDateTime]
            if let d = isoPlain.date(from: trimmed) { return d }

            for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd HH:mm:ss Z"] {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.dateFormat = format
                if let d = df.date(from: trimmed) { return d }
            }
        }
        return nil
    }

    private static func pollMediaControlCLI() -> MediaSnapshot? {
        guard let path = mediaControlPath else { return nil }
        guard let data = runMediaControl(path: path, arguments: ["get", "--now"])
                ?? runMediaControl(path: path, arguments: ["get"]) else {
            return nil
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = json["title"] as? String, !title.isEmpty else { return nil }
        let artist = json["artist"] as? String ?? ""
        let album = json["album"] as? String ?? ""
        let bundle = json["bundleIdentifier"] as? String ?? ""
        let playbackRate = (json["playbackRate"] as? NSNumber)?.doubleValue
        let isPlaying = (json["playing"] as? Bool) ?? ((playbackRate ?? 0) > 0.01)
        let rawElapsed = (json["elapsedTime"] as? NSNumber)?.doubleValue
        let elapsedNow = (json["elapsedTimeNow"] as? NSNumber)?.doubleValue
        let duration = (json["duration"] as? NSNumber)?.doubleValue

        // MediaRemote's `elapsedTime` is a static anchor at `timestamp`; project it to `now` while playing.
        var computedElapsed: TimeInterval?
        var projectedToNow = false
        if isPlaying {
            if let base = rawElapsed, let ts = parseMediaControlTimestamp(json) {
                let effectiveRate = (playbackRate ?? 1.0) > 0.01 ? (playbackRate ?? 1.0) : 1.0
                let delta = max(0, Date().timeIntervalSince(ts))
                computedElapsed = base + delta * effectiveRate
                projectedToNow = true
            } else if let nowVal = elapsedNow {
                computedElapsed = nowVal
            } else {
                computedElapsed = rawElapsed
            }
        } else {
            computedElapsed = rawElapsed ?? elapsedNow
            projectedToNow = true
        }
        if let e = computedElapsed, let d = duration, d > 0 {
            computedElapsed = min(max(0, e), d)
        } else if let e = computedElapsed {
            computedElapsed = max(0, e)
        }

        let artworkData = (json["artworkData"] as? String).flatMap { Data(base64Encoded: $0) }
        return MediaSnapshot(
            title: title,
            artist: artist,
            album: album,
            bundleIdentifier: bundle,
            appName: friendlyAppName(bundleID: bundle),
            isPlaying: isPlaying,
            elapsedTime: computedElapsed,
            duration: duration,
            artworkURL: nil,
            artworkData: artworkData,
            fallbackLyric: nil,
            skipLatencyCompensation: projectedToNow
        )
    }

    // MARK: Direct MediaRemote (macOS 14 - 15.3)

    private static let mediaRemoteHandle: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
    }()

    private static func pollMediaRemoteDirect() -> MediaSnapshot? {
        let ver = ProcessInfo.processInfo.operatingSystemVersion
        if ver.majorVersion > 15 || (ver.majorVersion == 15 && ver.minorVersion >= 4) {
            return nil
        }
        guard let handle = mediaRemoteHandle,
              let getInfoSym = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") else { return nil }
        typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping (CFDictionary?) -> Void) -> Void
        let getInfo = unsafeBitCast(getInfoSym, to: GetInfoFn.self)

        let semaphore = DispatchSemaphore(value: 0)
        var captured: [String: Any]?
        getInfo(DispatchQueue.global(qos: .utility)) { dict in
            captured = dict as? [String: Any]
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 0.25)
        guard let info = captured,
              let title = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String, !title.isEmpty else { return nil }
        let artist = info["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? ""
        let album = info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? ""
        let rate = info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? 0
        let rawElapsed = info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double
        let timestamp = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date
        let duration = info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double
        let isPlaying = rate > 0.01
        var elapsed = rawElapsed
        var projectedToNow = false
        if isPlaying, let base = rawElapsed, let ts = timestamp {
            elapsed = base + max(0, Date().timeIntervalSince(ts)) * rate
            projectedToNow = true
        }
        if let e = elapsed, let d = duration, d > 0 {
            elapsed = min(max(0, e), d)
        }
        let artworkData = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
        let bundle = (info["kMRMediaRemoteNowPlayingInfoClientPropertiesData"] as? String) ?? ""
        return MediaSnapshot(
            title: title,
            artist: artist,
            album: album,
            bundleIdentifier: bundle,
            appName: friendlyAppName(bundleID: bundle),
            isPlaying: isPlaying,
            elapsedTime: elapsed,
            duration: duration,
            artworkURL: nil,
            artworkData: artworkData,
            fallbackLyric: nil,
            skipLatencyCompensation: projectedToNow
        )
    }

    // MARK: NetEase Cloud Music via CoreAudio, Local SQLite & Accessibility

    private static func pollNetEaseMusic(
        app: NSRunningApplication,
        hasAccessibility: Bool,
        isOutputtingAudio: Bool
    ) -> MediaSnapshot? {
        let pid = app.processIdentifier
        let localRecord = NetEaseLocalStoreReader.readLatestTrack()

        var songID = localRecord?.songID
        var title = localRecord?.title ?? ""
        var artist = localRecord?.artist ?? ""
        let album = localRecord?.album ?? ""
        let artworkURL = localRecord?.artworkURL
        var duration = localRecord?.duration
        var elapsed: TimeInterval?
        var isElapsedEstimated = false
        var fallbackLyric: String?
        var fallbackLyricCandidates: [String] = []
        var axMenuIsPlaying: Bool?
        var axButtonIsPlaying: Bool?

        // 1. Fallback to CGWindowList for window title ("歌曲名 - 歌手" or similar) if SQLite has no track
        if title.isEmpty {
            let windowTitles = cgWindowTitles(for: pid)
            for wt in windowTitles {
                if let parsed = parseTrackWindowTitle(wt, ignoredTitles: ["网易云音乐", "NeteaseMusic", "NetEase Cloud Music", "桌面歌词", ""]) {
                    title = parsed.title
                    artist = parsed.artist
                    break
                }
            }
        }

        // 2. If Accessibility is granted, enable CEF AXEnhancedUserInterface + AXManualAccessibility
        if hasAccessibility {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)

            if let menuState = inspectNetEaseMenuBar(appElement: appElement) {
                axMenuIsPlaying = menuState.isPlaying
                if title.isEmpty, let menuTrack = menuState.trackTitle,
                   let parsed = parseTrackWindowTitle(menuTrack, ignoredTitles: ["网易云音乐", "NeteaseMusic"]) {
                    title = parsed.title
                    artist = parsed.artist
                }
            }

            let axInfo = inspectNetEaseWindows(appElement: appElement, knownDuration: duration)
            axButtonIsPlaying = axInfo.buttonIsPlaying
            if title.isEmpty, let axTitle = axInfo.title, !axTitle.isEmpty {
                title = axTitle
                artist = axInfo.artist ?? artist
            }
            if let e = axInfo.elapsed {
                elapsed = e
                isElapsedEstimated = false
            }
            if let d = axInfo.duration, duration == nil || (duration ?? 0) <= 0 {
                duration = d
            }
            if let lyric = axInfo.menuBarLyric {
                fallbackLyric = lyric
            }
            fallbackLyricCandidates = axInfo.fallbackLyricCandidates
        }

        // 3. Play/Pause priority: AX menu bar -> AX bottom-bar button -> CoreAudio active output
        //    (NetEase 3.1.15 CEF keeps CoreAudio output running even when paused)
        let isPlaying: Bool
        if let axMenuIsPlaying {
            isPlaying = axMenuIsPlaying
        } else if let btn = axButtonIsPlaying {
            isPlaying = btn
        } else {
            isPlaying = isOutputtingAudio
        }

        // 4. Elapsed time priority:
        //    (1) Valid (elapsed, duration) from NetEase's AX UI
        //    (2) Otherwise if playtime from SQLite is recent & within [0, min(duration, 300)],
        //        seed elapsed = now - playtime + 0.65s (compensates NetEase's async SQLite flush delay)
        //    (3) Otherwise nil (controller seeds startup latency compensation and advances smoothly)
        if elapsed == nil, let playtime = localRecord?.playtime, let effectiveDuration = duration, effectiveDuration > 0 {
            let delta = Date().timeIntervalSince(playtime)
            if delta >= 0 && delta <= min(effectiveDuration, 300) {
                elapsed = min(effectiveDuration, delta + 0.65)
                isElapsedEstimated = true
            }
        }

        guard !title.isEmpty else { return nil }
        if let id = songID, id.isEmpty { songID = nil }
        return MediaSnapshot(
            title: title,
            artist: artist,
            album: album,
            bundleIdentifier: "com.netease.163music",
            appName: L10n.text("widgets.music.app.netease"),
            isPlaying: isPlaying,
            elapsedTime: elapsed,
            duration: duration,
            artworkURL: artworkURL,
            artworkData: nil,
            fallbackLyric: fallbackLyric,
            fallbackLyricCandidates: fallbackLyricCandidates,
            neteaseSongID: songID,
            isElapsedEstimated: isElapsedEstimated,
            trackPlaytime: localRecord?.playtime
        )
    }

    private static func pollGenericWindowMusic(
        app: NSRunningApplication,
        appName: String,
        bundleID: String,
        hasAccessibility: Bool,
        isOutputtingAudio: Bool
    ) -> MediaSnapshot? {
        var isPlaying = isOutputtingAudio
        if hasAccessibility {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            if let menuState = inspectNetEaseMenuBar(appElement: appElement) {
                isPlaying = menuState.isPlaying
            }
        }
        let titles = cgWindowTitles(for: app.processIdentifier)
        for wt in titles {
            if let parsed = parseTrackWindowTitle(wt, ignoredTitles: [appName, "QQMusic", ""]) {
                return MediaSnapshot(
                    title: parsed.title,
                    artist: parsed.artist,
                    album: "",
                    bundleIdentifier: bundleID,
                    appName: appName,
                    isPlaying: isPlaying,
                    elapsedTime: nil,
                    duration: nil,
                    artworkURL: nil,
                    artworkData: nil,
                    fallbackLyric: nil
                )
            }
        }
        return nil
    }

    private static func cgWindowTitles(for pid: pid_t) -> [String] {
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var results: [String] = []
        for entry in list {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? Int32, ownerPID == pid else { continue }
            if let name = entry[kCGWindowName as String] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                results.append(name.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        return results
    }

    static func parseTrackWindowTitle(_ raw: String, ignoredTitles: [String]) -> (title: String, artist: String)? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !ignoredTitles.contains(cleaned) else { return nil }
        for separator in [" - ", " — ", " – "] {
            let parts = cleaned.components(separatedBy: separator)
            if parts.count >= 2 {
                let left = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let right = parts.dropFirst().joined(separator: separator).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty { return (left, right) }
            }
        }
        return nil
    }

    private static func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func axChildren(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return [] }
        return children
    }

    private static func axVisibleChildren(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXVisibleChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return [] }
        return children
    }

    private static func axAnyText(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        if let str = value as? String { return str }
        if let attrStr = value as? NSAttributedString { return attrStr.string }
        return nil
    }

    private static func axFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, CFGetTypeID(posVal) == AXValueGetTypeID(),
              let sizeVal = sizeRef, CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        let gotPos = AXValueGetValue(posVal as! AXValue, .cgPoint, &point)
        let gotSize = AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        guard gotPos, gotSize else { return nil }
        return CGRect(origin: point, size: size)
    }

    private static func axNumericValue(_ ref: CFTypeRef?) -> (value: Double, isPercent: Bool)? {
        guard let ref else { return nil }
        if let num = ref as? NSNumber {
            let val = num.doubleValue
            return val.isFinite ? (val, false) : nil
        }
        if let str = ref as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.hasSuffix("%") {
                let numPart = trimmed.dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
                if let val = Double(numPart), val.isFinite {
                    return (val, true)
                }
            }
            if let clock = parseClockTime(trimmed), clock.isFinite {
                return (clock, false)
            }
            if let val = Double(trimmed), val.isFinite {
                return (val, false)
            }
        }
        return nil
    }

    private static func isLikelyLyricLine(_ text: String, ignored: Set<String>, trackTitle: String?) -> Bool {
        guard text.count >= 2, text.count <= 120 else { return false }
        if ignored.contains(text) { return false }
        if let trackTitle, !trackTitle.isEmpty, text.caseInsensitiveCompare(trackTitle) == .orderedSame {
            return false
        }
        if !extractClockTimes(from: text).isEmpty { return false }
        return true
    }

    private static func inspectNetEaseMenuBar(appElement: AXUIElement) -> (isPlaying: Bool, trackTitle: String?)? {
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef,
              CFGetTypeID(menuBar) == AXUIElementGetTypeID() else { return nil }
        let menuBarElement = menuBar as! AXUIElement
        for topItem in axChildren(menuBarElement) {
            let title = axString(topItem, kAXTitleAttribute) ?? ""
            guard title.contains("控制") || title.localizedCaseInsensitiveContains("control") || title.contains("播放") else { continue }
            for submenu in axChildren(topItem) {
                for item in axChildren(submenu) {
                    let itemTitle = (axString(item, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if itemTitle == "暂停" || itemTitle.localizedCaseInsensitiveCompare("Pause") == .orderedSame {
                        return (true, nil)
                    }
                    if itemTitle == "播放" || itemTitle.localizedCaseInsensitiveCompare("Play") == .orderedSame {
                        return (false, nil)
                    }
                }
            }
        }
        return nil
    }

    private struct NetEaseAXWindowInspection {
        var title: String?
        var artist: String?
        var elapsed: TimeInterval?
        var duration: TimeInterval?
        var menuBarLyric: String?
        var fallbackLyricCandidates: [String] = []
        var buttonIsPlaying: Bool?
        var windowCount: Int = 0
        var mainWindowFrame: CGRect?
        var visitedNodes: Int = 0
        var timeValues: [TimeInterval] = []
        var sliderRatio: Double?
        var sampleLabels: [String] = []
    }

    static func diagnoseNetEase() -> String {
        let axTrusted = AXIsProcessTrusted()
        let neteaseApp = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier?.lowercased() == "com.netease.163music"
        }
        let pid = neteaseApp?.processIdentifier
        let activeAudioBundles = CoreAudioOutputDetector.activeOutputBundleIDs()
        let isOutputtingAudio = activeAudioBundles.contains {
            $0 == "com.netease.163music" || $0.hasPrefix("com.netease.163music.")
        }
        let localRecord = NetEaseLocalStoreReader.readLatestTrack()

        var axMenuIsPlaying: Bool?
        var axInfo = NetEaseAXWindowInspection()

        if let app = neteaseApp, axTrusted {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            axMenuIsPlaying = inspectNetEaseMenuBar(appElement: appElement)?.isPlaying
            axInfo = inspectNetEaseWindows(
                appElement: appElement,
                knownDuration: localRecord?.duration,
                collectDiagnostics: true
            )
        }

        let resolvedDuration = axInfo.duration ?? localRecord?.duration
        let playtimeAgeSec = localRecord?.playtime.map { Date().timeIntervalSince($0) }
        let finiteOrNull: (Double?) -> Any = { val in
            guard let val, val.isFinite else { return NSNull() }
            return val
        }
        let frameString: Any = axInfo.mainWindowFrame.map {
            "(\(Int($0.origin.x)), \(Int($0.origin.y)), \(Int($0.size.width)), \(Int($0.size.height)))"
        } ?? NSNull()

        let payload: [String: Any] = [
            "axTrusted": axTrusted,
            "pid": pid.map { Int($0) } ?? NSNull(),
            "isOutputtingAudio": isOutputtingAudio,
            "axMenuIsPlaying": axMenuIsPlaying ?? NSNull(),
            "axButtonIsPlaying": axInfo.buttonIsPlaying ?? NSNull(),
            "windowCount": axInfo.windowCount,
            "mainWindowFrame": frameString,
            "visitedNodes": axInfo.visitedNodes,
            "foundTimes": axInfo.timeValues.filter(\.isFinite),
            "sliderRatio": finiteOrNull(axInfo.sliderRatio),
            "resolvedElapsed": finiteOrNull(axInfo.elapsed),
            "resolvedDuration": finiteOrNull(resolvedDuration),
            "menuBarLyric": axInfo.menuBarLyric ?? NSNull(),
            "sqliteTitle": localRecord?.title ?? NSNull(),
            "sqliteDuration": finiteOrNull(localRecord?.duration),
            "sqlitePlaytimeAgeSec": finiteOrNull(playtimeAgeSec),
            "sampleLabels": axInfo.sampleLabels
        ]

        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return "\(payload)"
    }

    private static func traverseNetEaseWindow(
        _ root: AXUIElement,
        bottomZoneTop: CGFloat?,
        maxNodes: Int,
        maxDepth: Int,
        collectDiagnostics: Bool,
        timeValues: inout [TimeInterval],
        sliderRatio: inout Double?,
        bestSliderWidth: inout CGFloat,
        buttonIsPlaying: inout Bool?,
        sampleLabels: inout [String]
    ) -> Int {
        var stack: [(AXUIElement, Int)] = [(root, 0)]
        var visited = 0

        let inspectableRoles: Set<String> = [
            kAXStaticTextRole as String,
            kAXGroupRole as String,
            kAXButtonRole as String,
            "AXLink",
            "AXGenericElement",
            kAXSliderRole as String,
            "AXProgressIndicator"
        ]

        while !stack.isEmpty && visited < maxNodes {
            let (el, depth) = stack.removeLast()
            visited += 1
            let role = axString(el, kAXRoleAttribute) ?? ""
            let isWindow = (depth == 0) || (role == (kAXWindowRole as String))
            let isWebArea = (role == "AXWebArea")

            var elFrame: CGRect?
            if let bottomZoneTop, !isWindow, !isWebArea {
                elFrame = axFrame(el)
                if let frame = elFrame, frame.height > 0, frame.maxY < bottomZoneTop {
                    continue
                }
            }

            if inspectableRoles.contains(role) {
                let valStr = axString(el, kAXValueAttribute)
                let titleStr = axString(el, kAXTitleAttribute)
                let descStr = axString(el, kAXDescriptionAttribute)
                let valDescStr = axString(el, "AXValueDescription")
                let helpStr = axString(el, "AXHelp")

                if collectDiagnostics, sampleLabels.count < 12 {
                    let parts: [(String, String?)] = [
                        ("v", valStr),
                        ("t", titleStr),
                        ("d", descStr),
                        ("vd", valDescStr),
                        ("h", helpStr)
                    ]
                    let nonEmpty = parts.compactMap { key, raw -> String? in
                        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !trimmed.isEmpty else { return nil }
                        let clipped = trimmed.count > 48 ? String(trimmed.prefix(48)) + "…" : trimmed
                        return "\(key)=\(clipped)"
                    }
                    if !nonEmpty.isEmpty {
                        sampleLabels.append("\(role): \(nonEmpty.joined(separator: ", "))")
                    }
                }

                if role == (kAXButtonRole as String), buttonIsPlaying == nil {
                    for rawLabel in [titleStr, descStr, helpStr].compactMap({ $0 }) {
                        let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                        if label == "暂停" || label.localizedCaseInsensitiveCompare("Pause") == .orderedSame {
                            buttonIsPlaying = true
                            break
                        }
                        if label == "播放" || label.localizedCaseInsensitiveCompare("Play") == .orderedSame {
                            buttonIsPlaying = false
                            break
                        }
                    }
                }

                if role == (kAXSliderRole as String) || role == "AXProgressIndicator" {
                    let desc = [descStr, titleStr, helpStr].compactMap { $0 }.joined(separator: " ")
                    let isVolumeSlider = desc.contains("音量") || desc.localizedCaseInsensitiveContains("volume")
                    if !isVolumeSlider {
                        for text in [valDescStr, valStr, titleStr, descStr, helpStr].compactMap({ $0 }) where !text.isEmpty {
                            let parsedTimes = extractClockTimes(from: text)
                            if !parsedTimes.isEmpty {
                                timeValues.append(contentsOf: parsedTimes)
                                break
                            }
                        }
                        var valRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &valRef) == .success,
                           let parsedVal = axNumericValue(valRef) {
                            var minRef: CFTypeRef?
                            var maxRef: CFTypeRef?
                            _ = AXUIElementCopyAttributeValue(el, kAXMinValueAttribute as CFString, &minRef)
                            _ = AXUIElementCopyAttributeValue(el, kAXMaxValueAttribute as CFString, &maxRef)
                            let lo = axNumericValue(minRef)?.value ?? 0
                            let hi = axNumericValue(maxRef)?.value ?? (parsedVal.isPercent ? 100 : 0)
                            let v = parsedVal.value
                            let width = (elFrame ?? axFrame(el))?.width ?? 0
                            if parsedVal.isPercent, v >= 0, v <= 100 {
                                if sliderRatio == nil || width > bestSliderWidth {
                                    sliderRatio = v / 100.0
                                    bestSliderWidth = width
                                }
                            } else if hi > lo, hi >= 10 {
                                let ratio = (v - lo) / (hi - lo)
                                if hi > 105, hi <= 14400 {
                                    timeValues.append(v)
                                    timeValues.append(hi)
                                }
                                if sliderRatio == nil || width > bestSliderWidth {
                                    sliderRatio = ratio
                                    bestSliderWidth = width
                                }
                            } else if hi > lo, hi > 0, v >= lo, v <= hi {
                                let ratio = (v - lo) / (hi - lo)
                                if sliderRatio == nil || width > bestSliderWidth {
                                    sliderRatio = ratio
                                    bestSliderWidth = width
                                }
                            }
                        }
                    }
                } else {
                    for text in [valStr, titleStr, descStr, valDescStr, helpStr].compactMap({ $0 }) where !text.isEmpty {
                        let parsedTimes = extractClockTimes(from: text)
                        if !parsedTimes.isEmpty {
                            timeValues.append(contentsOf: parsedTimes)
                            break
                        }
                    }
                }
            }

            if depth < maxDepth {
                for child in axChildren(el) {
                    stack.append((child, depth + 1))
                }
            }
        }

        return visited
    }

    private static func inspectNetEaseWindows(
        appElement: AXUIElement,
        knownDuration: TimeInterval? = nil,
        collectDiagnostics: Bool = false
    ) -> NetEaseAXWindowInspection {
        var result = NetEaseAXWindowInspection()
        var windowsRef: CFTypeRef?
        var bestSliderWidth: CGFloat = -1

        let ignoredLyricLabels: Set<String> = [
            "网易云音乐", "NeteaseMusic", "NetEase Cloud Music", "网易云音乐状态栏",
            "桌面歌词", "状态栏歌词", "菜单栏歌词", "歌词", "播放", "暂停", "上一首", "下一首",
            "锁定", "解锁", "关闭", "设置", "退出", "偏好设置", "控制", "歌曲", "菜单栏",
            "Play", "Pause", "Next", "Previous", "Lock", "Unlock", "Close", "Settings", "Status Bar"
        ]
        var lyricCandidates: [String] = []
        var seenLyricCandidates: Set<String> = []
        func appendLyricCandidate(_ raw: String?) {
            guard let raw else { return }
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isLikelyLyricLine(cleaned, ignored: ignoredLyricLabels, trackTitle: result.title) else { return }
            if seenLyricCandidates.insert(cleaned).inserted {
                lyricCandidates.append(cleaned)
            }
        }

        // 1. Check extras menu bar (NetEase status bar lyric if enabled) with full DFS (no early break!)
        var extrasRef: CFTypeRef?
        let extrasErr = AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef)
        if extrasErr == .success,
           let extras = extrasRef,
           CFGetTypeID(extras) == AXUIElementGetTypeID() {
            let extrasEl = extras as! AXUIElement
            var extrasStack: [(AXUIElement, Int)] = [(extrasEl, 0)]
            var extrasVisited = 0
            while !extrasStack.isEmpty && extrasVisited < 120 {
                let (el, depth) = extrasStack.removeLast()
                extrasVisited += 1
                let titleStr = axAnyText(el, kAXTitleAttribute)
                let valStr = axAnyText(el, kAXValueAttribute)
                let descStr = axAnyText(el, kAXDescriptionAttribute)
                let helpStr = axAnyText(el, "AXHelp")
                let valDescStr = axAnyText(el, "AXValueDescription")

                for candidate in [valStr, titleStr, descStr, helpStr, valDescStr] {
                    appendLyricCandidate(candidate)
                }

                if depth < 8 {
                    let children = axChildren(el)
                    let visible = axVisibleChildren(el)
                    var mergedChildren = children
                    for vc in visible where !mergedChildren.contains(where: { CFEqual($0, vc) }) {
                        mergedChildren.append(vc)
                    }
                    for child in mergedChildren.reversed() {
                        extrasStack.append((child, depth + 1))
                    }
                }
            }
        }

        let windowsErr = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
        let windows = (windowsErr == .success ? (windowsRef as? [AXUIElement]) : nil) ?? []
        result.windowCount = windows.count

        for window in windows {
            if result.title == nil, let wt = axString(window, kAXTitleAttribute),
               let parsed = parseTrackWindowTitle(wt, ignoredTitles: ["网易云音乐", "NeteaseMusic", "桌面歌词", ""]) {
                result.title = parsed.title
                result.artist = parsed.artist
            }
        }

        // Spatial bottom-zone reverse-order DFS on main window to reach CEF's bottom playback bar first
        let mainWindow = windows.first(where: { win in
            var mainRef: CFTypeRef?
            return AXUIElementCopyAttributeValue(win, kAXMainAttribute as CFString, &mainRef) == .success
                && (mainRef as? Bool) == true
        }) ?? windows.first

        if let mainWindow {
            let winFrame = axFrame(mainWindow)
            result.mainWindowFrame = winFrame
            let bottomZoneTop: CGFloat? = winFrame.flatMap { $0.height > 0 ? $0.maxY - 240 : nil }

            result.visitedNodes += traverseNetEaseWindow(
                mainWindow,
                bottomZoneTop: bottomZoneTop,
                maxNodes: 2000,
                maxDepth: 30,
                collectDiagnostics: collectDiagnostics,
                timeValues: &result.timeValues,
                sliderRatio: &result.sliderRatio,
                bestSliderWidth: &bestSliderWidth,
                buttonIsPlaying: &result.buttonIsPlaying,
                sampleLabels: &result.sampleLabels
            )

            // Fallback pass without spatial clipping for full-screen lyric mode or mini-player windows
            if bottomZoneTop != nil, result.timeValues.isEmpty, result.sliderRatio == nil {
                result.visitedNodes += traverseNetEaseWindow(
                    mainWindow,
                    bottomZoneTop: nil,
                    maxNodes: 1600,
                    maxDepth: 30,
                    collectDiagnostics: false,
                    timeValues: &result.timeValues,
                    sliderRatio: &result.sliderRatio,
                    bestSliderWidth: &bestSliderWidth,
                    buttonIsPlaying: &result.buttonIsPlaying,
                    sampleLabels: &result.sampleLabels
                )
            }
        }

        // 2. Always inspect all auxiliary NetEase windows (e.g. desktop lyrics, mini player, status bar windows)
        let lyricRoles: Set<String> = [
            kAXStaticTextRole as String,
            kAXGroupRole as String,
            kAXButtonRole as String,
            kAXTextFieldRole as String,
            "AXMenuBarItem",
            "AXUnknown"
        ]
        for window in windows {
            let isMain = mainWindow.map { CFEqual(window, $0) } ?? false
            guard !isMain else { continue }
            let winTitle = (axString(window, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let subrole = axString(window, kAXSubroleAttribute) ?? ""
            var winStack: [(AXUIElement, Int)] = [(window, 0)]
            var winVisited = 0
            while !winStack.isEmpty && winVisited < 80 {
                let (el, depth) = winStack.removeLast()
                winVisited += 1
                let role = axString(el, kAXRoleAttribute) ?? ""
                if lyricRoles.contains(role) {
                    for attr in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, "AXHelp"] {
                        if let raw = axAnyText(el, attr) {
                            appendLyricCandidate(raw)
                        }
                    }
                }
                if depth < 8 {
                    for child in axChildren(el).reversed() {
                        winStack.append((child, depth + 1))
                    }
                }
            }

            if subrole != "AXDialog",
               parseTrackWindowTitle(winTitle, ignoredTitles: Array(ignoredLyricLabels)) == nil {
                appendLyricCandidate(winTitle)
            }
        }

        // Remove exact trackTitle matches now that result.title is resolved
        if let title = result.title, !title.isEmpty {
            lyricCandidates.removeAll { $0.caseInsensitiveCompare(title) == .orderedSame }
        }
        result.fallbackLyricCandidates = lyricCandidates
        result.menuBarLyric = lyricCandidates.first

        let timeValues = result.timeValues
        var elapsed: TimeInterval?
        var duration: TimeInterval?
        if let known = knownDuration, known >= 15 {
            if timeValues.count >= 2 {
                // Reverse-order DFS visits the bottom playback bar first; check both [elapsed, total] and [total, elapsed],
                // preferring distinct pairs first to avoid duplicate container/text matches.
                for requireDistinct in [true, false] {
                    for i in 0..<(timeValues.count - 1) {
                        let a = timeValues[i], b = timeValues[i + 1]
                        if requireDistinct, abs(a - b) <= 0.5 { continue }
                        if abs(b - known) <= 3.0, a >= 0, a <= b + 1 {
                            elapsed = a
                            duration = b
                            break
                        }
                        if abs(a - known) <= 3.0, b >= 0, b <= a + 1 {
                            elapsed = b
                            duration = a
                            break
                        }
                    }
                    if elapsed != nil { break }
                }
            }
            if elapsed == nil, let ratio = result.sliderRatio {
                duration = known
                elapsed = known * max(0, min(1, ratio))
            }
        } else if timeValues.count >= 2 {
            for requireDistinct in [true, false] {
                for i in 0..<(timeValues.count - 1) {
                    let a = timeValues[i], b = timeValues[i + 1]
                    if requireDistinct, abs(a - b) <= 0.5 { continue }
                    if b >= 15, a >= 0, a <= b + 1 {
                        elapsed = a
                        duration = b
                        break
                    }
                    if a >= 15, b >= 0, b <= a + 1 {
                        elapsed = b
                        duration = a
                        break
                    }
                }
                if elapsed != nil { break }
            }
        } else if let ratio = result.sliderRatio, let total = timeValues.first, total >= 15 {
            duration = total
            elapsed = total * max(0, min(1, ratio))
        }

        result.elapsed = elapsed
        result.duration = duration
        return result
    }

    private static func extractClockTimes(from raw: String) -> [TimeInterval] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64 else { return [] }
        let ns = trimmed as NSString
        let matches = clockTimeRegex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [] }
        var times: [TimeInterval] = []
        times.reserveCapacity(matches.count)
        for match in matches {
            let token = ns.substring(with: match.range(at: 1))
            if let parsed = parseClockTime(token) {
                times.append(parsed)
            }
        }
        return times
    }

    static func parseClockTime(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard parts.allSatisfy({ $0.count <= 2 && $0.allSatisfy(\.isNumber) }) else { return nil }
        if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]), s < 60 {
            return m * 60 + s
        }
        if parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]), m < 60, s < 60 {
            return h * 3600 + m * 60 + s
        }
        return nil
    }

    // MARK: Apple Music & Spotify via Official AppleScript

    private static func pollScriptablePlayers(runningByBundle: [String: NSRunningApplication], filter: MusicPlayerFilter) -> MediaSnapshot? {
        if runningByBundle["com.apple.music"] != nil, filter.allows(bundleIdentifier: "com.apple.Music"),
           let music = queryAppleMusic() {
            if music.isPlaying { return music }
            if runningByBundle["com.spotify.client"] != nil, filter.allows(bundleIdentifier: "com.spotify.client"),
               let spotify = querySpotify(), spotify.isPlaying {
                return spotify
            }
            return music
        }
        if runningByBundle["com.spotify.client"] != nil, filter.allows(bundleIdentifier: "com.spotify.client"),
           let spotify = querySpotify() {
            return spotify
        }
        return nil
    }

    private static func runAppleScript(_ source: String) -> String? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        guard error == nil else { return nil }
        return result.stringValue
    }

    private static func queryAppleMusic() -> MediaSnapshot? {
        let source = """
        tell application "Music"
            if player state is stopped then return ""
            set st to (player state as string)
            set nm to name of current track
            set ar to artist of current track
            set al to album of current track
            set pos to player position
            set dur to duration of current track
            return st & "|||" & nm & "|||" & ar & "|||" & al & "|||" & pos & "|||" & dur
        end tell
        """
        guard let out = runAppleScript(source), !out.isEmpty else { return nil }
        let parts = out.components(separatedBy: "|||")
        guard parts.count >= 6, !parts[1].isEmpty else { return nil }
        return MediaSnapshot(
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            bundleIdentifier: "com.apple.Music",
            appName: "Apple Music",
            isPlaying: parts[0] == "playing",
            elapsedTime: Double(parts[4]),
            duration: Double(parts[5]),
            artworkURL: nil,
            artworkData: nil,
            fallbackLyric: nil
        )
    }

    private static func querySpotify() -> MediaSnapshot? {
        let source = """
        tell application "Spotify"
            if player state is stopped then return ""
            set st to (player state as string)
            set nm to name of current track
            set ar to artist of current track
            set al to album of current track
            set pos to player position
            set dur to (duration of current track) / 1000
            set art to artwork url of current track
            return st & "|||" & nm & "|||" & ar & "|||" & al & "|||" & pos & "|||" & dur & "|||" & art
        end tell
        """
        guard let out = runAppleScript(source), !out.isEmpty else { return nil }
        let parts = out.components(separatedBy: "|||")
        guard parts.count >= 7, !parts[1].isEmpty else { return nil }
        return MediaSnapshot(
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            bundleIdentifier: "com.spotify.client",
            appName: "Spotify",
            isPlaying: parts[0] == "playing",
            elapsedTime: Double(parts[4]),
            duration: Double(parts[5]),
            artworkURL: URL(string: parts[6]),
            artworkData: nil,
            fallbackLyric: nil
        )
    }

    // MARK: Playback Commands

    enum Command { case playPause, next, previous }

    static func sendCommand(_ command: Command, bundleIdentifier: String?, hasAccessibility: Bool) {
        // 1. Optional media-control CLI
        if let path = mediaControlPath {
            let arg: String = switch command {
            case .playPause: "toggle-play-pause"
            case .next: "next-track"
            case .previous: "previous-track"
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = [arg]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            if (try? proc.run()) != nil { return }
        }

        // 2. Direct AppleScript for Music / Spotify
        switch bundleIdentifier?.lowercased() {
        case "com.apple.music":
            let cmd = command == .playPause ? "playpause" : command == .next ? "next track" : "previous track"
            _ = runAppleScript("tell application \"Music\" to \(cmd)")
            return
        case "com.spotify.client":
            let cmd = command == .playPause ? "playpause" : command == .next ? "next track" : "previous track"
            _ = runAppleScript("tell application \"Spotify\" to \(cmd)")
            return
        case "com.netease.163music":
            if hasAccessibility, triggerNetEaseMenuCommand(command) {
                return
            }
        default:
            break
        }

        // 3. Fallback: standard macOS media key event (NX_KEYTYPE_PLAY / NEXT / PREVIOUS)
        postMediaKey(command)
    }

    private static func triggerNetEaseMenuCommand(_ command: Command) -> Bool {
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier?.lowercased() == "com.netease.163music"
        }) else { return false }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef,
              CFGetTypeID(menuBar) == AXUIElementGetTypeID() else { return false }
        let targets: [String] = switch command {
        case .playPause: ["暂停", "播放", "Pause", "Play"]
        case .next: ["下一首", "Next"]
        case .previous: ["上一首", "Previous"]
        }
        for topItem in axChildren(menuBar as! AXUIElement) {
            let title = axString(topItem, kAXTitleAttribute) ?? ""
            guard title.contains("控制") || title.localizedCaseInsensitiveContains("control") || title.contains("播放") else { continue }
            for submenu in axChildren(topItem) {
                for item in axChildren(submenu) {
                    let itemTitle = (axString(item, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if targets.contains(where: { itemTitle.localizedCaseInsensitiveCompare($0) == .orderedSame }) {
                        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                    }
                }
            }
        }
        return false
    }

    private static func postMediaKey(_ command: Command) {
        let keyCode: Int32 = switch command {
        case .playPause: 16 // NX_KEYTYPE_PLAY
        case .next: 17      // NX_KEYTYPE_NEXT
        case .previous: 18  // NX_KEYTYPE_PREVIOUS
        }
        func post(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyCode << 16) | (down ? 0xa00 : 0xb00))
            if let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent {
                event.post(tap: .cghidEventTap)
            }
        }
        post(down: true)
        post(down: false)
    }

    private static func friendlyAppName(bundleID: String) -> String {
        switch bundleID.lowercased() {
        case "com.netease.163music": return L10n.text("widgets.music.app.netease")
        case "com.apple.music": return "Apple Music"
        case "com.spotify.client": return "Spotify"
        case "com.tencent.qqmusicmac": return "QQ音乐"
        default:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return url.deletingPathExtension().lastPathComponent
            }
            return L10n.text("widgets.music.app.media")
        }
    }
}

// MARK: - MusicPlaybackController

@MainActor
final class MusicPlaybackController: ObservableObject {
    static let enabledKey = "widgetMusicEnabled"
    static let collapsedLyricsKey = "widgetMusicCollapsedLyrics"
    static let filterKey = "widgetMusicPlayerFilter"
    static let showTranslationKey = "widgetMusicShowTranslation"
    static let defaultOffsetKey = "widgetMusicDefaultOffset"
    static let vinylAnimationKey = "widgetMusicVinylAnimation"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { start() } else { stop() }
            onChange?()
        }
    }
    @Published var showsCollapsedLyrics: Bool {
        didSet {
            defaults.set(showsCollapsedLyrics, forKey: Self.collapsedLyricsKey)
            onChange?()
        }
    }
    @Published var playerFilter: MusicPlayerFilter {
        didSet {
            defaults.set(playerFilter.rawValue, forKey: Self.filterKey)
            pollNow()
            onChange?()
        }
    }
    @Published var showsTranslation: Bool {
        didSet {
            defaults.set(showsTranslation, forKey: Self.showTranslationKey)
            onChange?()
        }
    }
    @Published var defaultLyricOffset: TimeInterval {
        didSet {
            let clamped = defaultLyricOffset.isFinite ? min(5.0, max(-5.0, defaultLyricOffset)) : 0.0
            if clamped != defaultLyricOffset {
                defaultLyricOffset = clamped
                return
            }
            defaults.set(clamped, forKey: Self.defaultOffsetKey)
            lyricOffset = clamped
            updateActiveLyric()
            onChange?()
        }
    }
    @Published var showsVinylAnimation: Bool {
        didSet {
            defaults.set(showsVinylAnimation, forKey: Self.vinylAnimationKey)
            onChange?()
        }
    }

    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var lyricsSource: String?
    @Published private(set) var artworkImage: NSImage?
    @Published private(set) var currentElapsed: TimeInterval = 0
    @Published private(set) var activeLyricIndex: Int?
    @Published var lyricOffset: TimeInterval = 0
    @Published private(set) var isAccessibilityTrusted: Bool = AXIsProcessTrusted()
    @Published private(set) var neteaseRunning: Bool = false
    @Published private(set) var hasExactPlayheadSync: Bool = false

    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private let demo: Bool
    private let fetcher = LyricsFetcher()
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var pollInFlight = false
    private var lyricFetchTask: Task<Void, Never>?
    private var artworkFetchTask: Task<Void, Never>?
    private var lastTrackKey: String?
    private var lastTrackPlaytime: Date?
    private var lastReportedElapsed: TimeInterval?
    private var lastFallbackLyric: String?
    private var anchorElapsed: TimeInterval = 0
    private var anchorDate = Date()
    private var artworkCache: [String: NSImage] = [:]
    private var lastArtworkData: Data?

    var isActivelyPlaying: Bool {
        isEnabled && track?.isPlaying == true
    }

    var shouldShowInCollapsedBar: Bool {
        isEnabled && showsCollapsedLyrics && track?.isPlaying == true
    }

    var previousLyricLine: LyricLine? {
        guard let idx = activeLyricIndex, idx > 0, lyrics.indices.contains(idx - 1) else { return nil }
        return lyrics[idx - 1]
    }

    var currentLyricLine: LyricLine? {
        guard let idx = activeLyricIndex, lyrics.indices.contains(idx) else { return nil }
        return lyrics[idx]
    }

    var nextLyricLine: LyricLine? {
        guard let idx = activeLyricIndex, lyrics.indices.contains(idx + 1) else { return nil }
        return lyrics[idx + 1]
    }

    var upcomingLyricLine: LyricLine? {
        guard let idx = activeLyricIndex, lyrics.indices.contains(idx + 2) else { return nil }
        return lyrics[idx + 2]
    }

    /// The single line displayed in the collapsed island / menu bar.
    var collapsedLyricText: String? {
        guard let track, track.isPlaying else { return nil }
        if let line = currentLyricLine?.text, !line.isEmpty {
            return line
        }
        if let fallback = track.fallbackLyric, !fallback.isEmpty {
            return fallback
        }
        return track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)"
    }

    init(defaults: UserDefaults = .standard, demo: Bool = false) {
        self.defaults = defaults
        self.demo = demo
        self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        self.showsCollapsedLyrics = defaults.object(forKey: Self.collapsedLyricsKey) as? Bool ?? true
        self.playerFilter = defaults.string(forKey: Self.filterKey).flatMap(MusicPlayerFilter.init(rawValue:)) ?? .musicApps
        self.showsTranslation = defaults.object(forKey: Self.showTranslationKey) as? Bool ?? true
        let rawOffset = defaults.object(forKey: Self.defaultOffsetKey) as? Double ?? 0.0
        let initialOffset = rawOffset.isFinite ? min(5.0, max(-5.0, rawOffset)) : 0.0
        self.defaultLyricOffset = initialOffset
        self.showsVinylAnimation = defaults.object(forKey: Self.vinylAnimationKey) as? Bool ?? true
        self.lyricOffset = initialOffset
        if demo {
            installDemoTrack()
        }
    }

    func start() {
        guard isEnabled else { return }
        if demo {
            installDemoTrack()
            return
        }
        stopTimers()
        pollNow()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollNow() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickClock() }
        }
    }

    func stop() {
        stopTimers()
        lyricFetchTask?.cancel()
        artworkFetchTask?.cancel()
    }

    private func stopTimers() {
        pollTimer?.invalidate(); pollTimer = nil
        tickTimer?.invalidate(); tickTimer = nil
    }

    func refreshAccessibilityStatus(prompt: Bool = false) {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            isAccessibilityTrusted = AXIsProcessTrustedWithOptions(options)
        } else {
            isAccessibilityTrusted = AXIsProcessTrusted()
        }
    }

    func openAccessibilitySettings() {
        refreshAccessibilityStatus(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func clearLyricsCache() {
        Task {
            await fetcher.clearCache()
            await MainActor.run {
                lastTrackKey = nil
                lyrics = []
                activeLyricIndex = nil
                if let track {
                    fetchLyricsAndArtwork(for: track)
                }
            }
        }
    }

    func togglePlayPause() {
        guard !demo else {
            if var t = track {
                t.isPlaying.toggle()
                track = t
                anchorElapsed = currentElapsed
                anchorDate = Date()
                onChange?()
            }
            return
        }
        let bundle = track?.bundleIdentifier
        let trusted = isAccessibilityTrusted
        Task.detached(priority: .userInitiated) {
            MediaDetector.sendCommand(.playPause, bundleIdentifier: bundle, hasAccessibility: trusted)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in self?.pollNow() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in self?.pollNow() }
    }

    func nextTrack() {
        guard !demo else { return }
        let bundle = track?.bundleIdentifier
        let trusted = isAccessibilityTrusted
        Task.detached(priority: .userInitiated) {
            MediaDetector.sendCommand(.next, bundleIdentifier: bundle, hasAccessibility: trusted)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.pollNow() }
    }

    func previousTrack() {
        guard !demo else { return }
        let bundle = track?.bundleIdentifier
        let trusted = isAccessibilityTrusted
        Task.detached(priority: .userInitiated) {
            MediaDetector.sendCommand(.previous, bundleIdentifier: bundle, hasAccessibility: trusted)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.pollNow() }
    }

    func nudgeLyricOffset(_ delta: TimeInterval) {
        lyricOffset = max(-10, min(10, (lyricOffset + delta).rounded(toPlaces: 1)))
        updateActiveLyric()
    }

    func resetLyricOffset() {
        lyricOffset = defaultLyricOffset
        updateActiveLyric()
    }

    func seekLocalLyricClock(to seconds: TimeInterval) {
        let upperBound: TimeInterval
        if let duration = track?.duration, duration > 0 {
            upperBound = duration
        } else {
            upperBound = max(0, seconds)
        }
        let clamped = min(max(0, seconds), upperBound)
        anchorElapsed = clamped
        anchorDate = Date()
        currentElapsed = clamped
        lyricOffset = 0
        updateActiveLyric()
        onChange?()
    }

    func openPlayerApp() {
        let bundleID = track?.bundleIdentifier ?? "com.netease.163music"
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func pollNow() {
        guard isEnabled, !demo, !pollInFlight else { return }
        pollInFlight = true
        let filter = playerFilter
        let trusted = AXIsProcessTrusted()
        if trusted != isAccessibilityTrusted { isAccessibilityTrusted = trusted }
        let isNetEaseRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier?.lowercased() == "com.netease.163music"
        }
        if isNetEaseRunning != neteaseRunning { neteaseRunning = isNetEaseRunning }

        let pollStartedAt = Date()
        Task.detached(priority: .utility) {
            let snapshot = MediaDetector.poll(filter: filter, hasAccessibility: trusted)
            let latency = Date().timeIntervalSince(pollStartedAt)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.pollInFlight = false
                self.apply(snapshot: snapshot, pollLatency: latency)
            }
        }
    }

    private func apply(snapshot: MediaSnapshot?, pollLatency: TimeInterval = 0) {
        guard let snapshot else {
            hasExactPlayheadSync = false
            lastReportedElapsed = nil
            if track != nil {
                track = nil
                lyrics = []
                activeLyricIndex = nil
                artworkImage = nil
                lastArtworkData = nil
                lastTrackKey = nil
                lastTrackPlaytime = nil
                onChange?()
            }
            return
        }

        let hasDirectExactTime = (snapshot.elapsedTime != nil && !snapshot.isElapsedEstimated)
        let candidateList: [String] = {
            var all = snapshot.fallbackLyricCandidates
            if let single = snapshot.fallbackLyric?.trimmingCharacters(in: .whitespacesAndNewlines),
               !single.isEmpty,
               !all.contains(single) {
                all.insert(single, at: 0)
            }
            return all
        }()
        let hasLiveFallbackLyric = !candidateList.isEmpty
        hasExactPlayheadSync = hasDirectExactTime || hasLiveFallbackLyric

        let now = Date()
        let prevTrack = track
        let incomingBundle = snapshot.bundleIdentifier.lowercased()
        let isNetEase = incomingBundle == "com.netease.163music"
        let samePlayer = prevTrack?.bundleIdentifier.lowercased() == incomingBundle
        let sameTitleArtist = prevTrack.map {
            $0.title.lowercased() == snapshot.title.lowercased()
                && $0.artist.lowercased() == snapshot.artist.lowercased()
        } ?? false
        let preserveTrackMetadata = samePlayer && sameTitleArtist
        let resolvedSongID: String? = isNetEase
            ? (snapshot.neteaseSongID ?? (preserveTrackMetadata ? prevTrack?.neteaseSongID : nil))
            : nil
        let resolvedDuration: TimeInterval = snapshot.duration ?? (preserveTrackMetadata ? (prevTrack?.duration ?? 0) : 0)
        let resolvedArtworkURL: URL? = snapshot.artworkURL ?? (preserveTrackMetadata ? prevTrack?.artworkURL : nil)

        let nextTrack = NowPlayingTrack(
            title: snapshot.title,
            artist: snapshot.artist,
            album: snapshot.album,
            bundleIdentifier: snapshot.bundleIdentifier,
            appName: snapshot.appName,
            isPlaying: snapshot.isPlaying,
            elapsedTime: snapshot.elapsedTime ?? (preserveTrackMetadata ? currentElapsed : 0),
            duration: resolvedDuration,
            artworkURL: resolvedArtworkURL,
            artworkData: snapshot.artworkData,
            fallbackLyric: candidateList.first ?? snapshot.fallbackLyric,
            fallbackLyricCandidates: candidateList,
            sampledAt: now,
            neteaseSongID: resolvedSongID
        )

        let trackChanged = nextTrack.trackKey != lastTrackKey
        let playingChanged = track?.isPlaying != nextTrack.isPlaying
        let replayedSameTrack: Bool = {
            guard !trackChanged,
                  let newPlaytime = snapshot.trackPlaytime,
                  let oldPlaytime = lastTrackPlaytime else { return false }
            return newPlaytime.timeIntervalSince(oldPlaytime) > 1.0
        }()

        let latencyComp = snapshot.skipLatencyCompensation ? 0 : min(0.5, max(0, pollLatency * 0.5))
        let isIntegerReported: Bool = {
            guard let r = snapshot.elapsedTime, !snapshot.isElapsedEstimated else { return false }
            return abs(r - r.rounded()) < 0.001
        }()

        if trackChanged {
            lastTrackKey = nextTrack.trackKey
            lastTrackPlaytime = snapshot.trackPlaytime
            lastReportedElapsed = (!snapshot.isElapsedEstimated) ? snapshot.elapsedTime : nil
            lastFallbackLyric = snapshot.fallbackLyric?.trimmingCharacters(in: .whitespacesAndNewlines)
            lyricOffset = defaultLyricOffset
            lyrics = []
            lyricsSource = nil
            activeLyricIndex = nil
            if let r = snapshot.elapsedTime {
                let midpointBonus: TimeInterval = (isIntegerReported && nextTrack.isPlaying) ? 0.50 : 0
                anchorElapsed = r + midpointBonus + (nextTrack.isPlaying ? latencyComp : 0)
            } else {
                // Compensate startup + track-switch detection latency when player omits exact elapsed time.
                anchorElapsed = nextTrack.isPlaying ? 0.85 : 0
            }
            anchorDate = now
            currentElapsed = anchorElapsed
            track = nextTrack
            if let data = snapshot.artworkData, let img = NSImage(data: data) {
                lastArtworkData = data
                artworkImage = img
            } else {
                lastArtworkData = nil
                artworkImage = nil
            }
            fetchLyricsAndArtwork(for: nextTrack)
            onChange?()
        } else {
            let interpolated = interpolatedElapsed(at: now)
            var snappedFromFallbackLyric = false
            if replayedSameTrack {
                lastTrackPlaytime = snapshot.trackPlaytime
                lastReportedElapsed = (!snapshot.isElapsedEstimated) ? snapshot.elapsedTime : nil
                let seed = (snapshot.elapsedTime ?? 0) + (nextTrack.isPlaying ? latencyComp : 0)
                anchorElapsed = seed
                anchorDate = now
                currentElapsed = seed
            } else if playingChanged, !nextTrack.isPlaying {
                anchorElapsed = interpolated
                anchorDate = now
                currentElapsed = interpolated
            } else if let reported = snapshot.elapsedTime, !snapshot.isElapsedEstimated {
                let prev = lastReportedElapsed
                lastReportedElapsed = reported
                if isIntegerReported && nextTrack.isPlaying {
                    // Edge-triggered sync for integer-second clocks (e.g. NetEase "01:23" -> "01:24"):
                    // Never snap backwards to the integer floor mid-second!
                    let pollHalfInterval: TimeInterval = 0.175
                    if let prev, abs((reported - prev) - 1.0) < 0.01 {
                        // Exact +1s transition edge: real audio is at reported + half poll interval + latency.
                        let edgeTarget = reported + pollHalfInterval + latencyComp
                        if abs(edgeTarget - interpolated) > 0.22 || playingChanged {
                            anchorElapsed = edgeTarget
                            anchorDate = now
                            currentElapsed = edgeTarget
                        }
                    } else if let prev, abs(reported - prev) < 0.01 {
                        // Same integer second as last poll: keep monotonic clock unless outside [reported - 0.15, reported + 1.35].
                        if playingChanged {
                            let resumed = max(interpolated, reported + 0.35 + latencyComp)
                            anchorElapsed = resumed
                            anchorDate = now
                            currentElapsed = resumed
                        } else if interpolated < reported - 0.15 {
                            let nudged = reported + 0.35 + latencyComp
                            anchorElapsed = nudged
                            anchorDate = now
                            currentElapsed = nudged
                        } else if interpolated > reported + 1.35 {
                            let clamped = reported + 0.95
                            anchorElapsed = clamped
                            anchorDate = now
                            currentElapsed = clamped
                        }
                    } else {
                        // First integer reading or user seeked to a different second.
                        let seekTarget = reported + 0.45 + latencyComp
                        anchorElapsed = seekTarget
                        anchorDate = now
                        currentElapsed = seekTarget
                    }
                } else {
                    // Fractional playhead (or paused): direct latency-compensated sync.
                    let target = reported + (nextTrack.isPlaying ? latencyComp : 0)
                    if abs(target - interpolated) > 0.40 || playingChanged {
                        anchorElapsed = target
                        anchorDate = now
                        currentElapsed = target
                    }
                }
            } else if (snapshot.elapsedTime == nil || snapshot.isElapsedEstimated),
                      nextTrack.isPlaying,
                      !candidateList.isEmpty,
                      !lyrics.isEmpty {
                if let match = matchBestLyricLine(from: candidateList, near: interpolated) {
                    let fallbackChanged = match.candidate != lastFallbackLyric
                    lastFallbackLyric = match.candidate
                    let target = match.line.time + (fallbackChanged ? 0.18 + latencyComp : 0.35)
                    if fallbackChanged || abs(match.line.time - interpolated) > 1.0 {
                        anchorElapsed = target
                        anchorDate = now
                        currentElapsed = target
                        snappedFromFallbackLyric = true
                    }
                }
            } else if playingChanged {
                anchorElapsed = interpolated
                anchorDate = now
                currentElapsed = interpolated
            }

            var merged = nextTrack
            merged.elapsedTime = currentElapsed
            if merged.duration <= 0, preserveTrackMetadata, let existingDuration = prevTrack?.duration, existingDuration > 0 {
                merged.duration = existingDuration
            }
            if merged.artworkURL == nil, preserveTrackMetadata { merged.artworkURL = prevTrack?.artworkURL }
            if merged.neteaseSongID == nil, isNetEase, preserveTrackMetadata { merged.neteaseSongID = prevTrack?.neteaseSongID }
            track = merged

            if let data = snapshot.artworkData,
               (artworkImage == nil || data != lastArtworkData),
               let img = NSImage(data: data) {
                lastArtworkData = data
                artworkImage = img
            }
            updateActiveLyric()
            if playingChanged || replayedSameTrack || snappedFromFallbackLyric { onChange?() }
        }
    }

    private static func normalizeForLyricMatch(_ text: String) -> String {
        let lowered = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(filtered))
    }

    private func matchBestLyricLine(from candidates: [String], near referenceTime: TimeInterval) -> (candidate: String, line: LyricLine)? {
        for raw in candidates {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            if let matched = matchLyricLine(for: cleaned, near: referenceTime) {
                return (cleaned, matched)
            }
        }
        return nil
    }

    private func matchLyricLine(for fallback: String, near referenceTime: TimeInterval) -> LyricLine? {
        let query = Self.normalizeForLyricMatch(fallback)
        guard !query.isEmpty, !lyrics.isEmpty else { return nil }

        let exactMatches = lyrics.filter { Self.normalizeForLyricMatch($0.text) == query }
        if exactMatches.count == 1 {
            return exactMatches[0]
        }
        if exactMatches.count > 1 {
            return exactMatches.min { abs($0.time - referenceTime) < abs($1.time - referenceTime) }
        }

        guard query.count >= 3 else { return nil }
        let substringMatches = lyrics.filter { line in
            let normalized = Self.normalizeForLyricMatch(line.text)
            guard normalized.count >= 3 else { return false }
            return normalized.contains(query) || query.contains(normalized)
        }
        if substringMatches.count == 1 {
            return substringMatches[0]
        }
        if substringMatches.count > 1 {
            if let nearby = substringMatches
                .filter({ abs($0.time - referenceTime) <= 3.5 })
                .min(by: { abs($0.time - referenceTime) < abs($1.time - referenceTime) }) {
                return nearby
            }
            return substringMatches.min { lhs, rhs in
                let lhsLen = Self.normalizeForLyricMatch(lhs.text).count
                let rhsLen = Self.normalizeForLyricMatch(rhs.text).count
                let lhsDiff = abs(lhsLen - query.count)
                let rhsDiff = abs(rhsLen - query.count)
                if lhsDiff != rhsDiff { return lhsDiff < rhsDiff }
                return abs(lhs.time - referenceTime) < abs(rhs.time - referenceTime)
            }
        }
        return nil
    }

    func liveElapsed(at now: Date) -> TimeInterval {
        interpolatedElapsed(at: now)
    }

    private func interpolatedElapsed(at now: Date) -> TimeInterval {
        guard track?.isPlaying == true else { return anchorElapsed }
        let raw = anchorElapsed + max(0, now.timeIntervalSince(anchorDate))
        if let duration = track?.duration, duration > 0 {
            return min(duration, raw)
        }
        return raw
    }

    private func tickClock() {
        guard let track, track.isPlaying else { return }
        let next = interpolatedElapsed(at: Date())
        currentElapsed = next
        updateActiveLyric()
    }

    private func updateActiveLyric() {
        let nextIndex = LRCParser.activeIndex(in: lyrics, at: currentElapsed + lyricOffset)
        if nextIndex != activeLyricIndex {
            activeLyricIndex = nextIndex
            if showsCollapsedLyrics { onChange?() }
        }
    }

    private func fetchLyricsAndArtwork(for track: NowPlayingTrack) {
        lyricFetchTask?.cancel()
        artworkFetchTask?.cancel()
        let key = track.trackKey
        let title = track.title
        let artist = track.artist
        let duration = track.duration
        let bundleIdentifier = track.bundleIdentifier
        let neteaseSongID = bundleIdentifier.lowercased() == "com.netease.163music" ? track.neteaseSongID : nil

        if let directURL = track.artworkURL {
            loadArtwork(from: directURL, expectedKey: key)
        }

        lyricFetchTask = Task { [weak self] in
            guard let self else { return }
            let fetched = await self.fetcher.fetch(
                title: title,
                artist: artist,
                duration: duration,
                bundleIdentifier: bundleIdentifier,
                neteaseSongID: neteaseSongID
            )
            guard !Task.isCancelled, self.lastTrackKey == key else { return }
            if let fetched {
                self.lyrics = fetched.lines
                self.lyricsSource = fetched.source
                if let dur = fetched.matchedDuration, dur > 0, (self.track?.duration ?? 0) <= 0 {
                    self.track?.duration = dur
                }
                if self.artworkImage == nil, let urlStr = fetched.artworkURL, let url = URL(string: urlStr) {
                    self.loadArtwork(from: url, expectedKey: key)
                }
                let candidates = self.track?.fallbackLyricCandidates ?? []
                if let match = self.matchBestLyricLine(from: candidates, near: self.currentElapsed) {
                    self.anchorElapsed = match.line.time + 0.25
                    self.anchorDate = Date()
                    self.currentElapsed = self.anchorElapsed
                    self.lastFallbackLyric = match.candidate
                }
                self.updateActiveLyric()
                self.onChange?()
            }
        }
    }

    private func loadArtwork(from url: URL, expectedKey: String) {
        let urlKey = url.absoluteString
        if let cached = artworkCache[urlKey] {
            artworkImage = cached
            return
        }
        artworkFetchTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = NSImage(data: data) else { return }
            await MainActor.run { [weak self] in
                guard let self, self.lastTrackKey == expectedKey else { return }
                self.artworkCache[urlKey] = image
                self.artworkImage = image
            }
        }
    }

    private func installDemoTrack() {
        let sampleTrack = NowPlayingTrack(
            title: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            bundleIdentifier: "com.netease.163music",
            appName: L10n.text("widgets.music.app.netease"),
            isPlaying: true,
            elapsedTime: 52,
            duration: 269,
            artworkURL: nil,
            artworkData: nil,
            fallbackLyric: nil,
            sampledAt: Date()
        )
        track = sampleTrack
        lastTrackKey = sampleTrack.trackKey
        anchorElapsed = 52
        anchorDate = Date()
        currentElapsed = 52
        lyrics = [
            LyricLine(time: 0, text: "故事的小黄花", translation: nil),
            LyricLine(time: 45, text: "从出生那年就飘着", translation: nil),
            LyricLine(time: 50, text: "童年的荡秋千 随记忆一直晃到现在", translation: nil),
            LyricLine(time: 60, text: "吹着前奏望着天空 我想起花瓣试着掉落", translation: nil)
        ]
        activeLyricIndex = 2
        hasExactPlayheadSync = true
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (self * factor).rounded() / factor
    }
}
