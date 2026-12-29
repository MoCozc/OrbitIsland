import AppKit
import PacerCore
import SwiftUI

/// Compact live lyric ticker shown in the collapsed island bar and menu bar when music is playing.
/// Keeps a fixed slot width so the collapsed bar never resizes as lyrics change length,
/// and scrolls overflowing lines once from right to left in sync with the audio playhead.
struct CompactMusicLyricView: View {
    @ObservedObject var music: MusicPlaybackController
    var maxWidth: CGFloat = 96
    var fontSize: CGFloat = 11.5
    @Environment(\.pacerPreviewPalette) private var previewPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandLayoutProbe) private var layoutProbe
    @State private var lineStartDate = Date()

    private var palette: PacerPalette { previewPalette ?? .current }

    /// Exact active lyric timing window `(start, duration)` when LRC timestamps are available.
    private var activeLyricWindow: (start: TimeInterval, duration: TimeInterval)? {
        guard let curr = music.currentLyricLine else { return nil }
        if let next = music.nextLyricLine {
            let delta = next.time - curr.time
            if delta >= 0.8 && delta <= 30.0 {
                return (curr.time, delta)
            }
        }
        if let total = music.track?.duration, total > curr.time + 0.8 {
            let remaining = total - curr.time
            if remaining <= 20.0 {
                return (curr.time, remaining)
            }
        }
        return nil
    }

    var body: some View {
        if let text = music.collapsedLyricText {
            let slotWidth = max(48, maxWidth)
            let natural = CompactStatusText.naturalWidth(text, size: fontSize) + 2
            let overflow = max(0, natural - slotWidth)
            let shouldScroll = overflow > 1.5 && music.isActivelyPlaying && !layoutProbe && !reduceMotion

            HStack(spacing: 5) {
                MusicWaveBadge(
                    isPlaying: music.isActivelyPlaying && !layoutProbe,
                    tint: Color(red: 0.95, green: 0.26, blue: 0.32)
                )
                ZStack(alignment: .leading) {
                    if shouldScroll {
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                            scrollingLyricContent(
                                text: text,
                                natural: natural,
                                slotWidth: slotWidth,
                                overflow: overflow,
                                now: context.date
                            )
                        }
                        .id(text)
                        .transition(reduceMotion || layoutProbe ? .opacity : .asymmetric(
                            insertion: .offset(y: 6).combined(with: .opacity),
                            removal: .offset(y: -6).combined(with: .opacity)
                        ))
                    } else {
                        staticLyricContent(
                            text: text,
                            slotWidth: slotWidth,
                            fadesTrailing: overflow > 1.5
                        )
                        .id(text)
                        .transition(reduceMotion || layoutProbe ? .opacity : .asymmetric(
                            insertion: .offset(y: 6).combined(with: .opacity),
                            removal: .offset(y: -6).combined(with: .opacity)
                        ))
                    }
                }
                .frame(width: slotWidth, alignment: .leading)
                .clipped()
                .animation(reduceMotion || layoutProbe ? nil : .easeOut(duration: 0.24), value: text)
            }
            .fixedSize()
            .onChange(of: text) { _, _ in
                lineStartDate = Date()
            }
            .onAppear {
                lineStartDate = Date()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        }
    }

    private func staticLyricContent(text: String, slotWidth: CGFloat, fadesTrailing: Bool) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(palette.primary)
            .lineLimit(1)
            .fixedSize()
            .frame(width: slotWidth, alignment: .leading)
            .clipped()
            .mask {
                LinearGradient(
                    stops: fadesTrailing
                        ? [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)]
                        : [.init(color: .black, location: 0), .init(color: .black, location: 1)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
    }

    /// Estimate vocal singing duration for LRC-only lines so long instrumental interludes
    /// after a lyric do not slow down its horizontal scroll.
    private static func estimatedVocalDuration(for text: String) -> TimeInterval {
        var seconds: TimeInterval = 0
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar) {
                seconds += 0.06
            } else if scalar.value >= 0x2E80 {
                // CJK / full-width syllable
                seconds += 0.27
            } else {
                // Latin / digit character
                seconds += 0.085
            }
        }
        return max(1.6, min(9.5, seconds + 0.50))
    }

    /// Computes the horizontal pixel position (`sungX`) of the currently sung syllable/word
    /// within `text`, preferring exact NetEase YRC word timestamps and falling back to
    /// vocal-paced LRC interpolation when YRC is unavailable.
    private func currentSungX(
        for text: String,
        natural: CGFloat,
        now: Date
    ) -> CGFloat {
        let audioNow = music.liveElapsed(at: now) + music.lyricOffset

        // 1. Word-by-word YRC timestamps (exact millisecond syllable tracking)
        if let curr = music.currentLyricLine,
           curr.text == text,
           let words = curr.words,
           !words.isEmpty {
            if audioNow <= words[0].start {
                return 0
            }
            if let last = words.last, audioNow >= last.start + last.duration {
                return natural
            }
            var prefix = ""
            for word in words {
                let wordEnd = word.start + word.duration
                if audioNow < word.start {
                    // Brief vocal pause before this word: stay cleanly at the boundary.
                    return CompactStatusText.naturalWidth(prefix, size: fontSize)
                }
                let nextPrefix = prefix + word.text
                if audioNow <= wordEnd {
                    let beforeW = CompactStatusText.naturalWidth(prefix, size: fontSize)
                    let afterW = CompactStatusText.naturalWidth(nextPrefix, size: fontSize)
                    let frac = word.duration > 0.001
                        ? min(1.0, max(0.0, (audioNow - word.start) / word.duration))
                        : 1.0
                    return beforeW + CGFloat(frac) * (afterW - beforeW)
                }
                prefix = nextPrefix
            }
            return natural
        }

        // 2. Standard LRC fallback (immune to long post-line instrumental interludes)
        if let window = activeLyricWindow {
            let lineDur = window.duration
            let estVocal = Self.estimatedVocalDuration(for: text)
            let effectiveVocal: TimeInterval
            if let exactEnd = music.currentLyricLine?.endTime, exactEnd > window.start + 0.4 {
                effectiveVocal = exactEnd - window.start
            } else if lineDur > estVocal * 1.35 {
                // Likely followed by an instrumental break: pace scroll to natural singing time.
                effectiveVocal = estVocal
            } else {
                effectiveVocal = max(0.4, lineDur * 0.92)
            }
            let frac = min(1.0, max(0.0, (audioNow - window.start) / max(0.4, effectiveVocal)))
            return CGFloat(frac) * natural
        }

        // 3. Fallback when no timed lyrics exist (e.g. long song title)
        let speed: CGFloat = 34
        let elapsed = max(0, now.timeIntervalSince(lineStartDate))
        return min(natural, CGFloat(elapsed) * speed)
    }

    private func scrollingLyricContent(
        text: String,
        natural: CGFloat,
        slotWidth: CGFloat,
        overflow: CGFloat,
        now: Date
    ) -> some View {
        // Keep the currently sung character centered at `slotWidth / 2`, clamped to `[-overflow, 0]`
        // so the start/end never expose blank margins and scrolling stops once the full line is shown.
        let sungX = currentSungX(for: text, natural: natural, now: now)
        let offset = min(0, max(-overflow, (slotWidth * 0.5) - sungX))
        let fadeLeading = offset < -1.0
        let fadeTrailing = offset > -(overflow - 1.0)

        return Text(text)
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(palette.primary)
            .lineLimit(1)
            .frame(width: natural, alignment: .leading)
            .offset(x: offset)
            .frame(width: slotWidth, alignment: .leading)
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: fadeLeading ? .clear : .black, location: 0),
                        .init(color: .black, location: fadeLeading ? 0.08 : 0),
                        .init(color: .black, location: fadeTrailing ? 0.90 : 1),
                        .init(color: fadeTrailing ? .clear : .black, location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
    }
}

/// Subtle animated 3-bar audio equalizer glyph.
private struct MusicWaveBadge: View {
    let isPlaying: Bool
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !isPlaying || reduceMotion {
            Image(systemName: "music.note")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 12, height: 12)
        } else {
            TimelineView(.periodic(from: .now, by: 0.28)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate
                let h1 = 4 + 6 * abs(sin(phase * 3.1))
                let h2 = 4 + 7 * abs(sin(phase * 3.9 + 1.1))
                let h3 = 4 + 5.5 * abs(sin(phase * 2.7 + 2.3))
                HStack(alignment: .bottom, spacing: 1.5) {
                    Capsule().fill(tint).frame(width: 2, height: h1)
                    Capsule().fill(tint).frame(width: 2, height: h2)
                    Capsule().fill(tint).frame(width: 2, height: h3)
                }
                .frame(width: 12, height: 12, alignment: .bottom)
                .animation(.easeInOut(duration: 0.24), value: phase)
            }
        }
    }
}

// MARK: - Overview Bento Tile

/// Compact glass thumbnail card for the Overview Bento deck (~76pt tall).
/// Tapping the inline Play/Pause button toggles playback without navigating; tapping the tile opens Music detail.
struct MusicOverviewTile: View {
    @ObservedObject var music: MusicPlaybackController
    let openDetail: () -> Void

    @State private var hovered = false
    @State private var playHovered = false

    private static let crimson = Color(red: 0.95, green: 0.25, blue: 0.31)
    private static let indigo = Color(red: 0.42, green: 0.30, blue: 0.88)

    var body: some View {
        let isLight = PacerPalette.light
        let isPlaying = music.isActivelyPlaying

        HStack(spacing: 8) {
            Button(action: openDetail) {
                HStack(spacing: 9) {
                    MusicArtworkThumbnail(image: music.artworkImage, size: 40, cornerRadius: 9, isPlaying: isPlaying)

                    VStack(alignment: .leading, spacing: 2.5) {
                        if let track = music.track {
                            Text(track.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PacerPalette.primary)
                                .lineLimit(1)

                            Text(tileSubtitle(for: track))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(music.currentLyricLine != nil ? PacerPalette.secondary : PacerPalette.tertiary)
                                .lineLimit(1)

                            if track.duration > 0 {
                                let ratio = min(1, max(0, music.currentElapsed / track.duration))
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(PacerPalette.track)
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Self.crimson, Color(red: 0.98, green: 0.44, blue: 0.40)],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(width: max(3, geo.size.width * ratio))
                                    }
                                }
                                .frame(height: 2.5)
                                .padding(.top, 2)
                            }
                        } else {
                            HStack(spacing: 4) {
                                Text(L10n.text("widgets.music.title"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(PacerPalette.primary)
                                    .lineLimit(1)
                            }
                            Text(L10n.text("widgets.music.idle"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(PacerPalette.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let track = music.track {
                Button {
                    music.togglePlayPause()
                } label: {
                    Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(
                            track.isPlaying
                                ? .white
                                : PacerPalette.primary
                        )
                        .offset(x: track.isPlaying ? 0 : 0.5)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(
                                track.isPlaying
                                    ? Self.crimson.opacity(playHovered ? 1.0 : 0.90)
                                    : PacerPalette.overlay(playHovered ? 0.16 : 0.10)
                            )
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { playHovered = $0 }
                .help(L10n.text(track.isPlaying ? "widgets.music.pause" : "widgets.music.play"))
                .accessibilityLabel(L10n.text(track.isPlaying ? "widgets.music.pause" : "widgets.music.play"))
            } else {
                Button(action: openDetail) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PacerPalette.tertiary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(PacerPalette.overlay(isLight ? (hovered ? 0.065 : 0.045) : (hovered ? 0.085 : 0.055)))
                .overlay {
                    if isPlaying {
                        LinearGradient(
                            colors: [
                                Self.crimson.opacity(isLight ? 0.11 : 0.18),
                                Self.indigo.opacity(isLight ? 0.07 : 0.14),
                                .clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(
                            isPlaying
                                ? Self.crimson.opacity(hovered ? 0.34 : 0.22)
                                : PacerPalette.overlay(hovered ? 0.16 : 0.09),
                            lineWidth: 0.75
                        )
                )
        }
        .onHover { hovered = $0 }
    }

    private func tileSubtitle(for track: NowPlayingTrack) -> String {
        if let lyric = music.currentLyricLine?.text, !lyric.isEmpty {
            return lyric
        }
        if let fallback = track.fallbackLyric, !fallback.isEmpty {
            return fallback
        }
        return track.artist.isEmpty ? track.appName : track.artist
    }
}

// MARK: - Panoramic 2-Column Detail View

/// Wide 2-column panoramic Nook X music player (~720pt wide × ~168pt tall) with live multi-line synced lyrics.
struct MusicDetailView: View {
    @ObservedObject var music: MusicPlaybackController
    @AppStorage("widgetMusicDismissedAXHint") private var dismissedAXHint = false
    @State private var showsOffsetControls = false
    @State private var progressHovered = false
    @State private var openAppHovered = false
    @State private var scrubRatio: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let crimsonDark = Color(red: 0.96, green: 0.27, blue: 0.34)
    private static let crimsonLight = Color(red: 0.87, green: 0.19, blue: 0.26)
    private static let coral = Color(red: 0.99, green: 0.46, blue: 0.38)
    private static let indigo = Color(red: 0.40, green: 0.30, blue: 0.88)
    private static let syncedGreen = Color(red: 0.20, green: 0.78, blue: 0.45)

    private func crimsonAccent(isLight: Bool) -> Color {
        isLight ? Self.crimsonLight : Self.crimsonDark
    }

    var body: some View {
        let isLight = PacerPalette.light

        Group {
            if let track = music.track {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 14) {
                        leftPlayerColumn(track: track, isLight: isLight)
                            .frame(width: 292)

                        LinearGradient(
                            colors: [
                                .clear,
                                PacerPalette.hairline.opacity(isLight ? 0.90 : 0.75),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(width: 1)
                        .padding(.vertical, 10)

                        rightLyricsStage(track: track, isLight: isLight)
                            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                    .frame(height: 148)

                    if showsOffsetControls && !music.lyrics.isEmpty {
                        lyricOffsetPopoverRow(isLight: isLight)
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }

                    if !dismissedAXHint && !music.isAccessibilityTrusted && track.bundleIdentifier.lowercased() == "com.netease.163music" {
                        accessibilityBanner
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
                .background {
                    ambientArtworkWash(isLight: isLight, active: music.isActivelyPlaying)
                }
            } else {
                idleCard(isLight: isLight)
            }
        }
        .padding(.horizontal, IslandMetrics.rowInset)
    }

    // MARK: Left Column — 88×88 Artwork + Vinyl Disc, Metadata, Circular Transport & Scrubbable Progress

    private func leftPlayerColumn(track: NowPlayingTrack, isLight: Bool) -> some View {
        let accent = crimsonAccent(isLight: isLight)
        let isPlaying = music.isActivelyPlaying

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 12) {
                MusicVinylArtworkCluster(
                    image: music.artworkImage,
                    isPlaying: isPlaying,
                    accent: accent,
                    isLight: isLight,
                    showsVinyl: music.showsVinylAnimation
                )

                VStack(alignment: .leading, spacing: 0) {
                    // Subtle source label + 5-bar live spectrum + open-player button
                    HStack(spacing: 6) {
                        MusicSpectrumEqualizer(
                            isPlaying: isPlaying,
                            accent: accent,
                            rose: Self.coral
                        )
                        Text(track.appName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(PacerPalette.tertiary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Button {
                            music.openPlayerApp()
                        } label: {
                            Image(systemName: "arrow.up.forward.app")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(openAppHovered ? PacerPalette.primary : PacerPalette.tertiary)
                                .frame(width: 20, height: 20)
                                .background(
                                    Circle().fill(openAppHovered ? PacerPalette.hover : .clear)
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .onHover { openAppHovered = $0 }
                        .help(L10n.text("widgets.music.open_player"))
                        .accessibilityLabel(L10n.text("widgets.music.open_player"))
                    }

                    Spacer(minLength: 3)

                    Text(track.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(PacerPalette.primary)
                        .lineLimit(1)

                    if !track.displaySubtitle.isEmpty {
                        Text(track.displaySubtitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PacerPalette.secondary)
                            .lineLimit(1)
                            .padding(.top, 1.5)
                    }

                    Spacer(minLength: 6)

                    // Sleek circular transport controls
                    HStack(spacing: 9) {
                        MusicControlButton(
                            symbol: "backward.fill",
                            size: 11.5,
                            isLight: isLight,
                            label: L10n.text("widgets.music.previous")
                        ) {
                            music.previousTrack()
                        }
                        MusicControlButton(
                            symbol: track.isPlaying ? "pause.fill" : "play.fill",
                            size: 13.5,
                            prominent: true,
                            accentFill: accent,
                            isLight: isLight,
                            label: L10n.text(track.isPlaying ? "widgets.music.pause" : "widgets.music.play")
                        ) {
                            music.togglePlayPause()
                        }
                        MusicControlButton(
                            symbol: "forward.fill",
                            size: 11.5,
                            isLight: isLight,
                            label: L10n.text("widgets.music.next")
                        ) {
                            music.nextTrack()
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 88, maxHeight: 88, alignment: .leading)
            }

            // Full-width interactive click/drag progress bar + timestamps + sync dot & 微调 pill
            progressSection(elapsed: music.currentElapsed, duration: track.duration, isLight: isLight)
        }
    }

    private func progressSection(elapsed: TimeInterval, duration: TimeInterval, isLight: Bool) -> some View {
        let accent = crimsonAccent(isLight: isLight)
        let canScrub = duration > 0
        let displayRatio = scrubRatio ?? (canScrub ? min(1, max(0, elapsed / duration)) : 0)
        let displayElapsed = scrubRatio.map { $0 * duration } ?? elapsed
        let interactive = canScrub && (progressHovered || scrubRatio != nil)
        let trackHeight: CGFloat = interactive ? 5.5 : 4
        let thumbSize: CGFloat = scrubRatio != nil ? 11 : 9
        let seekTooltip = L10n.language == .simplifiedChinese
            ? "点击或拖动进度条对齐歌词"
            : "Click or drag to align lyrics"

        return VStack(spacing: 4) {
            GeometryReader { geo in
                let width = geo.size.width
                let thumbX = min(max(0, width * displayRatio - thumbSize / 2), max(0, width - thumbSize))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(PacerPalette.track)
                        .frame(height: trackHeight)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accent, Self.coral],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: canScrub ? max(4, width * displayRatio) : 0, height: trackHeight)

                    if interactive {
                        Circle()
                            .fill(Color.white)
                            .overlay(
                                Circle()
                                    .strokeBorder(accent, lineWidth: 1.5)
                            )
                            .shadow(color: Color.black.opacity(0.24), radius: 2.5, x: 0, y: 1)
                            .frame(width: thumbSize, height: thumbSize)
                            .offset(x: thumbX)
                            .transition(.opacity.combined(with: .scale(scale: 0.75)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard canScrub, width > 0 else { return }
                            let ratio = min(1, max(0, Double(value.location.x / width)))
                            scrubRatio = ratio
                            music.seekLocalLyricClock(to: ratio * duration)
                        }
                        .onEnded { value in
                            guard canScrub, width > 0 else {
                                scrubRatio = nil
                                return
                            }
                            let ratio = min(1, max(0, Double(value.location.x / width)))
                            music.seekLocalLyricClock(to: ratio * duration)
                            scrubRatio = nil
                        }
                )
            }
            .frame(height: 12)
            .onHover { hovering in
                progressHovered = hovering
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: interactive)
            .help(canScrub ? seekTooltip : "")
            .accessibilityLabel(seekTooltip)

            HStack(spacing: 6) {
                Text(Self.formatTime(displayElapsed))
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(scrubRatio != nil ? PacerPalette.primary : PacerPalette.tertiary)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    if canScrub {
                        syncStatusDot
                    }
                    if !music.lyrics.isEmpty {
                        lyricSyncPillButton(isLight: isLight)
                    }
                }

                Spacer(minLength: 4)

                Text(canScrub ? Self.formatTime(duration) : "--:--")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.tertiary)
            }
            .frame(height: 20)
        }
    }

    private var syncStatusDot: some View {
        let exact = music.hasExactPlayheadSync
        let isZh = L10n.language == .simplifiedChinese
        let tooltip = exact
            ? (isZh ? "进度已实时同步" : "Playhead synced live")
            : (isZh ? "当前为估算进度：在网易云顶部菜单「歌词」开启「状态栏歌词」即可自动同步实际进度，或点击右侧当前歌词一键对齐" : "Estimated playhead — enable NetEase Menu Bar Lyrics for automatic sync, or click the active lyric line to align")

        return Circle()
            .fill(exact ? Self.syncedGreen : PacerPalette.attention.opacity(0.85))
            .frame(width: 5.5, height: 5.5)
            .padding(3)
            .contentShape(Circle())
            .help(tooltip)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tooltip)
    }

    private func lyricSyncPillButton(isLight: Bool) -> some View {
        let accent = crimsonAccent(isLight: isLight)
        let hasOffset = music.lyricOffset != 0
        let active = showsOffsetControls
        let pillFill: Color = active
            ? accent.opacity(isLight ? 0.13 : 0.22)
            : PacerPalette.overlay(isLight ? 0.055 : 0.085)

        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                showsOffsetControls.toggle()
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(
                    hasOffset
                        ? String(format: "%+.1fs", music.lyricOffset)
                        : L10n.text("widgets.music.sync")
                )
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
            }
            .foregroundStyle((hasOffset || active) ? accent : PacerPalette.secondary)
            .padding(.horizontal, 7.5)
            .frame(height: 20)
            .background(pillFill, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        active ? accent.opacity(isLight ? 0.30 : 0.40) : .clear,
                        lineWidth: 0.65
                    )
            )
        }
        .buttonStyle(.plain)
        .help(L10n.text("widgets.music.sync_help"))
    }

    private func lyricOffsetPopoverRow(isLight: Bool) -> some View {
        let accent = crimsonAccent(isLight: isLight)
        let isZh = L10n.language == .simplifiedChinese
        let hasOffset = music.lyricOffset != 0
        let resetTitle = isZh ? "重置" : "Reset"

        return HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(hasOffset ? accent : PacerPalette.tertiary)
                Text(isZh ? "歌词对齐" : "Lyric Offset")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(PacerPalette.secondary)
                Text(hasOffset ? String(format: "%+.1fs", music.lyricOffset) : "0.0s")
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(hasOffset ? accent : PacerPalette.tertiary)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                MusicOffsetChipButton(title: "-2s", isLight: isLight) {
                    music.nudgeLyricOffset(-2.0)
                }
                MusicOffsetChipButton(title: "-0.5s", isLight: isLight) {
                    music.nudgeLyricOffset(-0.5)
                }
                MusicOffsetChipButton(
                    title: resetTitle,
                    isLight: isLight,
                    accent: hasOffset ? accent : nil,
                    disabled: !hasOffset
                ) {
                    music.resetLyricOffset()
                }
                .help(L10n.text("widgets.music.sync_reset"))
                MusicOffsetChipButton(title: "+0.5s", isLight: isLight) {
                    music.nudgeLyricOffset(0.5)
                }
                MusicOffsetChipButton(title: "+2s", isLight: isLight) {
                    music.nudgeLyricOffset(2.0)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(PacerPalette.overlay(isLight ? 0.045 : 0.065))
        )
    }

    // MARK: Right Column — Interactive 4-Line Live Synced Lyrics Stage

    private func rightLyricsStage(track: NowPlayingTrack, isLight: Bool) -> some View {
        let hasSynced = music.currentLyricLine != nil || music.nextLyricLine != nil || music.previousLyricLine != nil
        let accent = crimsonAccent(isLight: isLight)
        let isPlaying = music.isActivelyPlaying
        let alignTooltip = L10n.language == .simplifiedChinese
            ? "点击此句立即对齐歌词"
            : "Click to align lyrics to this line"

        return ZStack(alignment: .leading) {
            if hasSynced {
                VStack(alignment: .leading, spacing: 2.5) {
                    // Previous line (muted 12pt)
                    MusicInteractiveLyricRow(
                        lineTime: music.previousLyricLine?.time,
                        lineText: music.previousLyricLine?.text,
                        isCurrent: false,
                        accent: accent,
                        isLight: isLight,
                        tooltip: alignTooltip,
                        onAlign: alignLyric(to:)
                    ) {
                        Text(music.previousLyricLine?.text ?? " ")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(PacerPalette.tertiary)
                            .opacity(music.previousLyricLine == nil ? 0 : (isLight ? 0.65 : 0.55))
                            .lineLimit(1)
                    }

                    // Current active line (crisp bold 15.5pt + optional 11.5pt translation)
                    if let current = music.currentLyricLine {
                        MusicInteractiveLyricRow(
                            lineTime: current.time,
                            lineText: current.text,
                            isCurrent: true,
                            accent: accent,
                            isLight: isLight,
                            tooltip: alignTooltip,
                            onAlign: alignLyric(to:)
                        ) {
                            HStack(alignment: .center, spacing: 7) {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [accent, Self.coral],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 2.5, height: 15)
                                    .opacity(isPlaying ? 0.95 : 0.55)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(current.text)
                                        .font(.system(size: 15.5, weight: .bold))
                                        .foregroundStyle(PacerPalette.primary)
                                        .shadow(
                                            color: isPlaying ? accent.opacity(isLight ? 0.10 : 0.28) : .clear,
                                            radius: 8,
                                            x: 0,
                                            y: 0
                                        )
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)

                                    if music.showsTranslation, let trans = current.translation, !trans.isEmpty {
                                        Text(trans)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(PacerPalette.secondary)
                                            .opacity(isLight ? 0.86 : 0.82)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }

                    // Next line (12.5pt secondary)
                    MusicInteractiveLyricRow(
                        lineTime: music.nextLyricLine?.time,
                        lineText: music.nextLyricLine?.text,
                        isCurrent: false,
                        accent: accent,
                        isLight: isLight,
                        tooltip: alignTooltip,
                        onAlign: alignLyric(to:)
                    ) {
                        Text(music.nextLyricLine?.text ?? " ")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(PacerPalette.secondary)
                            .opacity(music.nextLyricLine == nil ? 0 : (isLight ? 0.85 : 0.80))
                            .lineLimit(1)
                    }

                    // Upcoming line (11.5pt muted)
                    MusicInteractiveLyricRow(
                        lineTime: music.upcomingLyricLine?.time,
                        lineText: music.upcomingLyricLine?.text,
                        isCurrent: false,
                        accent: accent,
                        isLight: isLight,
                        tooltip: alignTooltip,
                        onAlign: alignLyric(to:)
                    ) {
                        Text(music.upcomingLyricLine?.text ?? " ")
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(PacerPalette.tertiary)
                            .opacity(music.upcomingLyricLine == nil ? 0 : (isLight ? 0.58 : 0.48))
                            .lineLimit(1)
                    }
                }
                .id(music.activeLyricIndex ?? -1)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .offset(y: 8).combined(with: .opacity),
                            removal: .offset(y: -8).combined(with: .opacity)
                        )
                )
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipped()
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.06), location: 0.0),
                            .init(color: .black, location: 0.12),
                            .init(color: .black, location: 0.88),
                            .init(color: .black.opacity(0.06), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else if let fallback = track.fallbackLyric, !fallback.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fallback)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(PacerPalette.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary.opacity(0.75))
                    Text(L10n.text("widgets.music.lyrics_empty"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86), value: music.activeLyricIndex)
    }

    private func alignLyric(to time: TimeInterval) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.85)) {
            music.seekLocalLyricClock(to: time)
        }
    }

    // MARK: Idle State, Ambient Glow & Accessibility Strip

    private func idleCard(isLight: Bool) -> some View {
        let accent = crimsonAccent(isLight: isLight)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Self.crimsonDark.opacity(0.84), Self.indigo.opacity(0.80)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "music.note.list")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                }
                .frame(width: 56, height: 56)
                .shadow(color: Self.crimsonDark.opacity(isLight ? 0.16 : 0.28), radius: 10, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("widgets.music.idle"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PacerPalette.primary)
                    Text(L10n.text("widgets.music.lyrics_empty"))
                        .font(.system(size: 12))
                        .foregroundStyle(PacerPalette.secondary)
                }

                Spacer(minLength: 8)

                Button {
                    music.openPlayerApp()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 12.5))
                        Text(L10n.text("widgets.music.open_netease"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.92), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if !dismissedAXHint && !music.isAccessibilityTrusted && music.neteaseRunning {
                accessibilityBanner
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 16)
        .background(alignment: .leading) {
            ambientArtworkWash(isLight: isLight, active: false)
        }
    }

    private var accessibilityBanner: some View {
        let isLight = PacerPalette.light
        let dismissLabel = L10n.language == .simplifiedChinese ? "不再提示" : "Dismiss"

        return HStack(spacing: 6) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(PacerPalette.attention)
            Text(L10n.text("widgets.music.accessibility_hint"))
                .font(.system(size: 10.5))
                .foregroundStyle(PacerPalette.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button(L10n.text("widgets.music.grant_accessibility")) {
                music.openAccessibilitySettings()
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(PacerPalette.attention)
            .buttonStyle(.plain)

            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                    dismissedAXHint = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(PacerPalette.tertiary)
                    .frame(width: 16, height: 16)
                    .background(PacerPalette.overlay(isLight ? 0.06 : 0.09), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(dismissLabel)
            .accessibilityLabel(dismissLabel)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(PacerPalette.attention.opacity(isLight ? 0.10 : 0.12))
        )
    }

    /// Feather-light borderless ambient wash anchored behind the artwork/vinyl and trailing softly across the lyrics stage.
    private func ambientArtworkWash(isLight: Bool, active: Bool) -> some View {
        ZStack {
            RadialGradient(
                colors: [
                    Self.crimsonDark.opacity(isLight ? (active ? 0.13 : 0.055) : (active ? 0.23 : 0.10)),
                    Self.indigo.opacity(isLight ? (active ? 0.06 : 0.03) : (active ? 0.12 : 0.055)),
                    .clear
                ],
                center: UnitPoint(x: 0.11, y: 0.45),
                startRadius: 8,
                endRadius: 245
            )
            RadialGradient(
                colors: [
                    Self.coral.opacity(isLight ? (active ? 0.065 : 0.02) : (active ? 0.11 : 0.035)),
                    .clear
                ],
                center: UnitPoint(x: 0.22, y: 0.48),
                startRadius: 4,
                endRadius: 120
            )
            RadialGradient(
                colors: [
                    Self.indigo.opacity(isLight ? (active ? 0.055 : 0.025) : (active ? 0.10 : 0.045)),
                    Self.crimsonDark.opacity(isLight ? (active ? 0.03 : 0.01) : (active ? 0.055 : 0.02)),
                    .clear
                ],
                center: UnitPoint(x: 0.74, y: 0.50),
                startRadius: 12,
                endRadius: 290
            )
        }
        .allowsHitTesting(false)
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

/// Backward-compatible alias if any caller still refers to `MusicPanelSection`.
typealias MusicPanelSection = MusicDetailView

// MARK: - Shared Music Subcomponents

/// 88×88 rounded album sleeve with a spinning 80×80 grooved vinyl disc peeking from behind the right edge.
private struct MusicVinylArtworkCluster: View {
    let image: NSImage?
    let isPlaying: Bool
    let accent: Color
    let isLight: Bool
    var showsVinyl: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var baseAngle: Double = 0
    @State private var spinOrigin: Date?

    private static let degreesPerSecond: Double = 42
    private static let grooveInsets: [CGFloat] = [6.5, 11.5, 16.5, 21.5]

    private var shouldSpin: Bool { showsVinyl && isPlaying && !reduceMotion }

    var body: some View {
        ZStack(alignment: .leading) {
            if showsVinyl {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldSpin)) { context in
                    let elapsedSpin = spinOrigin.map { max(0, context.date.timeIntervalSince($0)) } ?? 0
                    let angle = baseAngle + elapsedSpin * Self.degreesPerSecond

                    vinylDisc
                        .rotationEffect(.degrees(angle))
                }
                .offset(x: isPlaying ? 30 : 26)
                .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.78), value: isPlaying)
            }

            MusicArtworkThumbnail(
                image: image,
                size: 88,
                cornerRadius: 18,
                isPlaying: isPlaying,
                elevated: true,
                showsCornerBadge: true
            )
        }
        .frame(width: showsVinyl ? 110 : 88, height: 88, alignment: .leading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: showsVinyl)
        .onAppear {
            if shouldSpin {
                spinOrigin = Date()
            }
        }
        .onChange(of: shouldSpin) { _, active in
            if active {
                spinOrigin = Date()
            } else if let origin = spinOrigin {
                let delta = max(0, Date().timeIntervalSince(origin)) * Self.degreesPerSecond
                baseAngle = (baseAngle + delta).truncatingRemainder(dividingBy: 360)
                spinOrigin = nil
            }
        }
    }

    private var vinylDisc: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.14, green: 0.14, blue: 0.17),
                            Color(red: 0.055, green: 0.055, blue: 0.075),
                            Color(red: 0.095, green: 0.095, blue: 0.12)
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 40
                    )
                )

            // Studio light sheen so vinyl rotation is crisp and tactile
            Circle()
                .fill(
                    AngularGradient(
                        stops: [
                            .init(color: .clear, location: 0.00),
                            .init(color: Color.white.opacity(isLight ? 0.16 : 0.14), location: 0.11),
                            .init(color: .clear, location: 0.23),
                            .init(color: .clear, location: 0.50),
                            .init(color: Color.white.opacity(isLight ? 0.12 : 0.10), location: 0.61),
                            .init(color: .clear, location: 0.73),
                            .init(color: .clear, location: 1.00)
                        ],
                        center: .center
                    )
                )

            ForEach(Self.grooveInsets, id: \.self) { inset in
                Circle()
                    .inset(by: inset)
                    .stroke(Color.white.opacity(0.065), lineWidth: 0.55)
            }

            // Crimson/accent center label + spindle hole
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [accent, Color(red: 0.99, green: 0.46, blue: 0.38)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                Circle()
                    .fill(Color(red: 0.07, green: 0.07, blue: 0.09))
                    .frame(width: 6, height: 6)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5)
                    )
            }
            .frame(width: 26, height: 26)

            Circle()
                .strokeBorder(Color.white.opacity(isLight ? 0.22 : 0.14), lineWidth: 0.7)
        }
        .frame(width: 80, height: 80)
        .shadow(color: Color.black.opacity(isLight ? 0.20 : 0.44), radius: 6, x: 2, y: 2)
    }
}

/// Fluid 5-bar crimson-to-rose live audio spectrum indicator.
private struct MusicSpectrumEqualizer: View {
    let isPlaying: Bool
    let accent: Color
    let rose: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let restingHeights: [CGFloat] = [3.5, 6.0, 8.5, 5.5, 3.5]
    private static let maxExtras: [Double] = [6.5, 8.5, 9.0, 8.0, 6.0]
    private static let frequencies: [Double] = [5.3, 6.7, 4.9, 7.1, 5.8]
    private static let phaseOffsets: [Double] = [0.0, 1.3, 2.5, 0.7, 1.9]

    var body: some View {
        let gradient = LinearGradient(
            colors: [accent, rose],
            startPoint: .bottom,
            endPoint: .top
        )

        if !isPlaying || reduceMotion {
            HStack(alignment: .bottom, spacing: 1.75) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(gradient)
                        .opacity(isPlaying ? 0.92 : 0.52)
                        .frame(width: 2, height: Self.restingHeights[index])
                }
            }
            .frame(width: 17, height: 12, alignment: .bottom)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate
                HStack(alignment: .bottom, spacing: 1.75) {
                    ForEach(0..<5, id: \.self) { index in
                        let f = Self.frequencies[index]
                        let o = Self.phaseOffsets[index]
                        let wave = 0.62 * abs(sin(phase * f + o)) + 0.38 * abs(sin(phase * (f * 0.57) + o * 1.7))
                        let height = 3.0 + Self.maxExtras[index] * wave
                        Capsule()
                            .fill(gradient)
                            .frame(width: 2, height: height)
                    }
                }
                .frame(width: 17, height: 12, alignment: .bottom)
            }
        }
    }
}

/// Interactive lyric row supporting 1-click alignment to `lineTime` with a subtle hover pill highlight.
private struct MusicInteractiveLyricRow<Content: View>: View {
    let lineTime: TimeInterval?
    let lineText: String?
    let isCurrent: Bool
    let accent: Color
    let isLight: Bool
    let tooltip: String
    let onAlign: (TimeInterval) -> Void
    @ViewBuilder let content: () -> Content

    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let lineTime, let lineText {
            Button {
                onAlign(lineTime)
            } label: {
                HStack(spacing: 6) {
                    content()
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if hovered {
                        Text(MusicDetailView.formatTime(lineTime))
                            .font(.system(size: 9.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(accent.opacity(isLight ? 0.90 : 0.95))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(accent.opacity(isLight ? 0.12 : 0.20))
                            )
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, isCurrent ? 3.5 : 2.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            hovered
                                ? (isCurrent
                                    ? accent.opacity(isLight ? 0.11 : 0.18)
                                    : PacerPalette.overlay(isLight ? 0.065 : 0.10))
                                : .clear
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            hovered ? accent.opacity(isLight ? 0.22 : 0.34) : .clear,
                            lineWidth: 0.6
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
            .help(tooltip)
            .accessibilityLabel("\(lineText), \(tooltip)")
        } else {
            content()
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MusicArtworkThumbnail: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    let isPlaying: Bool
    var elevated: Bool = false
    var showsCornerBadge: Bool = false

    private static let crimson = Color(red: 0.94, green: 0.24, blue: 0.30)
    private static let indigo = Color(red: 0.44, green: 0.28, blue: 0.86)

    var body: some View {
        let isLight = PacerPalette.light

        ZStack {
            if elevated {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Self.crimson.opacity(isPlaying ? (isLight ? 0.24 : 0.42) : (isLight ? 0.10 : 0.18)),
                                Self.indigo.opacity(isPlaying ? (isLight ? 0.16 : 0.30) : (isLight ? 0.07 : 0.12))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)
                    .blur(radius: isPlaying ? 14 : 9)
                    .offset(y: 4)
                    .allowsHitTesting(false)
            }

            ZStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Self.crimson.opacity(0.88), Self.indigo.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.36, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                if showsCornerBadge {
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(isLight ? 0.56 : 0.64))
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6)
                            )
                        Image(systemName: "music.note")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.95))
                    }
                    .frame(width: 20, height: 20)
                    .shadow(color: Color.black.opacity(0.24), radius: 3, x: 0, y: 1)
                    .padding(5.5)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isPlaying ? Color.white.opacity(isLight ? 0.42 : 0.22) : PacerPalette.overlay(0.14),
                        lineWidth: 0.75
                    )
            )
            .shadow(
                color: Color.black.opacity(elevated ? (isLight ? 0.16 : 0.34) : 0.16),
                radius: elevated ? 8 : 3,
                x: 0,
                y: elevated ? 3 : 1
            )
        }
        .frame(width: size, height: size)
    }
}

private struct MusicControlButton: View {
    let symbol: String
    var size: CGFloat = 12
    var prominent: Bool = false
    var accentFill: Color? = nil
    let isLight: Bool
    let label: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .offset(x: symbol == "play.fill" ? 1 : 0)
                .frame(width: prominent ? 34 : 28, height: prominent ? 34 : 28)
                .background(
                    Circle().fill(backgroundColor)
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            prominent ? Color.white.opacity(0.18) : PacerPalette.overlay(isLight ? 0.08 : 0.10),
                            lineWidth: 0.6
                        )
                )
                .shadow(
                    color: prominent && accentFill != nil ? (accentFill ?? .clear).opacity(isLight ? 0.24 : 0.36) : .clear,
                    radius: 6,
                    x: 0,
                    y: 2
                )
                .contentShape(Circle())
                .scaleEffect(hovered ? 1.06 : 1.0)
                .animation(.easeOut(duration: 0.12), value: hovered)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(label)
        .help(label)
    }

    private var foregroundColor: Color {
        if prominent, accentFill != nil {
            return .white
        }
        return prominent || hovered ? PacerPalette.primary : PacerPalette.secondary
    }

    private var backgroundColor: Color {
        if prominent, let accentFill {
            return accentFill.opacity(hovered ? 1.0 : 0.90)
        }
        if prominent {
            return PacerPalette.overlay(hovered ? 0.18 : 0.12)
        }
        return PacerPalette.overlay(
            isLight
                ? (hovered ? 0.11 : 0.055)
                : (hovered ? 0.14 : 0.075)
        )
    }
}

private struct MusicOffsetChipButton: View {
    let title: String
    let isLight: Bool
    var accent: Color? = nil
    var disabled: Bool = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, 7.5)
                .frame(height: 21)
                .background(
                    Capsule().fill(
                        PacerPalette.overlay(
                            isLight
                                ? (hovered && !disabled ? 0.13 : 0.07)
                                : (hovered && !disabled ? 0.17 : 0.10)
                        )
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovered = $0 }
    }

    private var foregroundColor: Color {
        if disabled {
            return PacerPalette.tertiary
        }
        return accent ?? PacerPalette.primary
    }
}
