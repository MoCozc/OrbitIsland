import AppKit
import Foundation
import PacerCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Localization

private enum FileShelfStrings {
    static var isChinese: Bool { L10n.language == .simplifiedChinese }

    static var dropWellTitle: String { isChinese ? "拖入文件暂存" : "Drop Files" }
    static var addShort: String { isChinese ? "添加" : "Add" }
    static var airDropShort: String { "AirDrop" }
    static var clearAll: String { isChinese ? "清空" : "Clear" }
    static var emptyPanoramicHeadline: String {
        isChinese
            ? "拖拽文件至此中转，随时拖出到任意应用"
            : "Stage files here, then drag out to any app"
    }
    static var badgeDrop: String { isChinese ? "拖入中转" : "Drop to Stage" }
    static var badgeDragOut: String { isChinese ? "直接拖出" : "Drag Out" }
    static var badgeAirDrop: String { isChinese ? "一键 AirDrop" : "One-Click AirDrop" }
    static var dropReleaseHint: String {
        isChinese ? "松开以加入暂存架" : "Release to stage files"
    }
    static var folderLabel: String { isChinese ? "文件夹" : "Folder" }
    static var missingLabel: String { isChinese ? "已移动" : "Missing" }
    static var openFile: String { isChinese ? "打开" : "Open" }
    static var revealInFinder: String { isChinese ? "在访达中显示" : "Reveal in Finder" }
    static var copyPath: String { isChinese ? "复制路径" : "Copy Path" }
    static var copiedPath: String { isChinese ? "已复制路径" : "Copied" }
    static var removeItem: String { isChinese ? "移除" : "Remove" }
    static var panelTitle: String { isChinese ? "选择要暂存的文件" : "Choose Files to Stage" }
    static var panelPrompt: String { isChinese ? "添加到暂存架" : "Add to Shelf" }

    static func stagedCount(_ count: Int) -> String {
        if isChinese {
            return "已暂存 \(count) 项"
        }
        return count == 1 ? "1 item staged" : "\(count) items staged"
    }
}

// MARK: - Model

struct ShelfFileItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let path: String
    let addedAt: Date

    init(id: UUID = UUID(), path: String, addedAt: Date = Date()) {
        self.id = id
        self.path = path
        self.addedAt = addedAt
    }

    var url: URL {
        URL(fileURLWithPath: path)
    }

    var fileName: String {
        let name = url.lastPathComponent
        return name.isEmpty ? path : name
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }

    var isDirectory: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    var formattedSize: String {
        if let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .totalFileSizeKey]) {
            if values.isDirectory == true {
                return FileShelfStrings.folderLabel
            }
            if let byteCount = values.fileSize ?? values.totalFileSize {
                return ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
            }
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let sizeNumber = attrs[.size] as? NSNumber {
            return ByteCountFormatter.string(fromByteCount: sizeNumber.int64Value, countStyle: .file)
        }
        return "—"
    }

    var standardizedPath: String {
        url.standardizedFileURL.path
    }
}

// MARK: - Store

@MainActor
final class FileShelfStore: ObservableObject {
    static let enabledKey = "widgetFileShelfEnabled"
    static let itemsKey = "widgetFileShelfItems"
    static let maxItems = 20

    @Published var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            onChange?()
        }
    }

    @Published private(set) var items: [ShelfFileItem] = []

    var onChange: (() -> Void)?

    let isDemo: Bool
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, demo: Bool = false) {
        self.defaults = defaults
        self.isDemo = demo

        if defaults.object(forKey: Self.enabledKey) != nil {
            self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        } else {
            self.isEnabled = true
        }

        let loaded = Self.loadItems(from: defaults)
        if demo {
            self.items = loaded.isEmpty ? Self.demoItems : Array(loaded.prefix(Self.maxItems))
        } else {
            let valid = Self.deduplicated(loaded.filter(\.exists))
            let capped = Array(valid.prefix(Self.maxItems))
            self.items = capped
            if capped != loaded {
                persistItems()
            }
        }
    }

    func add(urls: [URL]) {
        guard !urls.isEmpty else { return }

        var seenPaths = Set(items.map(\.standardizedPath))
        var additions: [ShelfFileItem] = []
        let now = Date()

        for rawURL in urls {
            guard rawURL.isFileURL else { continue }
            let resolvedURL = (rawURL as NSURL).filePathURL?.standardizedFileURL ?? rawURL.standardizedFileURL
            let standardized = resolvedURL.path
            guard !standardized.isEmpty else { continue }
            guard !seenPaths.contains(standardized) else { continue }
            if !isDemo && !FileManager.default.fileExists(atPath: standardized) {
                continue
            }
            seenPaths.insert(standardized)
            additions.append(ShelfFileItem(path: standardized, addedAt: now))
        }

        guard !additions.isEmpty else { return }

        var updated = additions + items
        if updated.count > Self.maxItems {
            updated = Array(updated.prefix(Self.maxItems))
        }
        items = updated
        persistItems()
        onChange?()
    }

    func remove(_ id: UUID) {
        let originalCount = items.count
        items.removeAll { $0.id == id }
        guard items.count != originalCount else { return }
        persistItems()
        onChange?()
    }

    func clearAll() {
        guard !items.isEmpty else { return }
        items.removeAll()
        persistItems()
        onChange?()
    }

    func revealInFinder(_ item: ShelfFileItem) {
        guard item.exists else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openFile(_ item: ShelfFileItem) {
        guard item.exists else { return }
        NSWorkspace.shared.open(item.url)
    }

    func copyPath(_ item: ShelfFileItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.path, forType: .string)
    }

    func shareViaAirDrop(_ urls: [URL]) {
        let validURLs = urls.filter { url in
            url.isFileURL && FileManager.default.fileExists(atPath: url.path)
        }
        guard !validURLs.isEmpty else { return }
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: validURLs)
    }

    func pickFiles() {
        Task { @MainActor [weak self] in
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.resolvesAliases = true
            panel.title = FileShelfStrings.panelTitle
            panel.prompt = FileShelfStrings.panelPrompt
            panel.level = .modalPanel
            NSApp.activate()
            let response = await panel.begin()
            guard response == .OK else { return }
            self?.add(urls: panel.urls)
        }
    }

    // MARK: - Persistence Helpers

    private func persistItems() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: Self.itemsKey)
    }

    private static func loadItems(from defaults: UserDefaults) -> [ShelfFileItem] {
        guard let data = defaults.data(forKey: itemsKey),
              let decoded = try? JSONDecoder().decode([ShelfFileItem].self, from: data)
        else { return [] }
        return decoded
    }

    private static func deduplicated(_ list: [ShelfFileItem]) -> [ShelfFileItem] {
        var seen = Set<String>()
        var result: [ShelfFileItem] = []
        result.reserveCapacity(list.count)
        for item in list {
            let key = item.standardizedPath
            if seen.insert(key).inserted {
                result.append(item)
            }
        }
        return result
    }

    private static var demoItems: [ShelfFileItem] {
        let now = Date()
        return [
            ShelfFileItem(path: "/Users/demo/Desktop/Product-Spec.pdf", addedAt: now),
            ShelfFileItem(path: "/Users/demo/Desktop/Island-Concept.png", addedAt: now.addingTimeInterval(-90)),
            ShelfFileItem(path: "/Users/demo/Documents/Release-Notes.md", addedAt: now.addingTimeInterval(-240))
        ]
    }
}

// MARK: - Drop Batch Collector

@MainActor
private final class DropURLCollector {
    private var slots: [URL?]
    private var remaining: Int
    private let onComplete: ([URL]) -> Void

    init(count: Int, onComplete: @escaping ([URL]) -> Void) {
        self.slots = Array(repeating: nil, count: count)
        self.remaining = count
        self.onComplete = onComplete
    }

    func receive(_ url: URL?, at index: Int) {
        if slots.indices.contains(index) {
            slots[index] = url
        }
        remaining -= 1
        if remaining <= 0 {
            let resolved = slots.compactMap { $0 }
            if !resolved.isEmpty {
                onComplete(resolved)
            }
        }
    }
}

// MARK: - Detail View

private enum ShelfGlowColors {
    static let indigo = Color(red: 0.37, green: 0.44, blue: 0.99)
    static let violet = Color(red: 0.56, green: 0.36, blue: 0.98)
    static let airDropBlue = Color(red: 0.28, green: 0.49, blue: 1.0)
    static let airDropViolet = Color(red: 0.52, green: 0.34, blue: 0.98)

    static var accentForeground: Color {
        PacerPalette.light
            ? Color(red: 0.34, green: 0.32, blue: 0.90)
            : Color(red: 0.62, green: 0.58, blue: 1.0)
    }
}

@MainActor
struct FileShelfDetailView: View {
    @ObservedObject var shelf: FileShelfStore

    @State private var isWellTargeted = false
    @State private var isGalleryTargeted = false
    @State private var isWellHovered = false

    private var accentColor: Color { PacerAccent.current.control }
    private var isAnyTargeted: Bool { isWellTargeted || isGalleryTargeted }

    var body: some View {
        HStack(spacing: 14) {
            leftControlZone
                .frame(width: 192)

            verticalHairlineDivider

            rightGalleryZone
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, IslandMetrics.rowInset)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 168, maxHeight: 168, alignment: .center)
    }

    // MARK: Zone 1 — Interactive Glowing Drop Well & Actions

    private var leftControlZone: some View {
        VStack(spacing: 8) {
            dropWell
            compactActionRow
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dropWell: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let active = isAnyTargeted
        let highlighted = active || isWellHovered

        return Button {
            shelf.pickFiles()
        } label: {
            ZStack {
                shape
                    .fill(
                        PacerPalette.light
                            ? Color.black.opacity(highlighted ? 0.035 : 0.02)
                            : Color.white.opacity(highlighted ? 0.055 : 0.03)
                    )

                RadialGradient(
                    colors: [
                        ShelfGlowColors.violet.opacity(glowPeakOpacity(active: active, hovered: isWellHovered)),
                        ShelfGlowColors.indigo.opacity(glowMidOpacity(active: active, hovered: isWellHovered)),
                        .clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.42),
                    startRadius: 4,
                    endRadius: active ? 116 : 92
                )
                .clipShape(shape)

                VStack(spacing: 4) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(highlighted ? ShelfGlowColors.accentForeground : PacerPalette.primary.opacity(0.88))
                        .scaleEffect(active ? 1.10 : (isWellHovered ? 1.04 : 1.0))
                        .shadow(
                            color: ShelfGlowColors.indigo.opacity(active ? 0.55 : (isWellHovered ? 0.28 : 0.14)),
                            radius: active ? 10 : 6,
                            y: 1
                        )

                    VStack(spacing: 1.5) {
                        Text(FileShelfStrings.dropWellTitle)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(active ? ShelfGlowColors.accentForeground : PacerPalette.primary)
                            .lineLimit(1)

                        Text(FileShelfStrings.stagedCount(shelf.items.count))
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(active ? ShelfGlowColors.accentForeground.opacity(0.85) : PacerPalette.tertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(
                shape.strokeBorder(
                    dropWellStrokeColor(active: active, hovered: isWellHovered),
                    style: StrokeStyle(
                        lineWidth: active ? 1.5 : (isWellHovered ? 1.15 : 1.0),
                        lineCap: .round,
                        dash: active ? [6, 4] : [4.5, 4]
                    )
                )
            )
            .shadow(
                color: ShelfGlowColors.violet.opacity(active ? (PacerPalette.light ? 0.24 : 0.40) : 0),
                radius: active ? 12 : 0
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                isWellHovered = hovering
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isWellTargeted) { providers in
            handleDrop(providers: providers)
        }
        .animation(.easeInOut(duration: 0.18), value: active)
    }

    private func glowPeakOpacity(active: Bool, hovered: Bool) -> Double {
        if active { return PacerPalette.light ? 0.26 : 0.40 }
        if hovered { return PacerPalette.light ? 0.16 : 0.25 }
        return PacerPalette.light ? 0.10 : 0.16
    }

    private func glowMidOpacity(active: Bool, hovered: Bool) -> Double {
        if active { return PacerPalette.light ? 0.14 : 0.22 }
        if hovered { return PacerPalette.light ? 0.08 : 0.13 }
        return PacerPalette.light ? 0.04 : 0.07
    }

    private func dropWellStrokeColor(active: Bool, hovered: Bool) -> Color {
        if active { return ShelfGlowColors.accentForeground.opacity(0.92) }
        if hovered { return ShelfGlowColors.accentForeground.opacity(0.55) }
        return PacerPalette.overlay(PacerPalette.light ? 0.16 : 0.18)
    }

    private var compactActionRow: some View {
        HStack(spacing: 6) {
            if shelf.items.isEmpty {
                Spacer(minLength: 0)
            }

            ShelfActionPill(
                symbol: "plus",
                title: FileShelfStrings.addShort
            ) {
                shelf.pickFiles()
            }

            if !shelf.items.isEmpty {
                ShelfAirDropPill(title: FileShelfStrings.airDropShort) {
                    shelf.shareViaAirDrop(shelf.items.map(\.url))
                }

                Spacer(minLength: 0)

                ShelfClearIconButton(help: FileShelfStrings.clearAll) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        shelf.clearAll()
                    }
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(height: 26)
    }

    // MARK: Vertical Divider

    private var verticalHairlineDivider: some View {
        let hairlineTint = PacerPalette.overlay(PacerPalette.light ? 0.13 : 0.16)
        return Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, hairlineTint, hairlineTint, .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1)
            .padding(.vertical, 6)
            .accessibilityHidden(true)
    }

    // MARK: Zone 2 — Floating File Gallery

    private var rightGalleryZone: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return ZStack {
            if shelf.items.isEmpty {
                emptyPanoramicGallery
            } else {
                populatedPanoramicGallery
            }

            if isGalleryTargeted {
                shape
                    .fill(
                        RadialGradient(
                            colors: [
                                ShelfGlowColors.indigo.opacity(PacerPalette.light ? 0.10 : 0.16),
                                .clear
                            ],
                            center: .center,
                            startRadius: 16,
                            endRadius: 240
                        )
                    )
                    .allowsHitTesting(false)

                shape
                    .strokeBorder(
                        ShelfGlowColors.accentForeground.opacity(0.65),
                        style: StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [6, 5])
                    )
                    .allowsHitTesting(false)

                if !shelf.items.isEmpty {
                    galleryDropReleaseBadge
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $isGalleryTargeted) { providers in
            handleDrop(providers: providers)
        }
        .animation(.easeInOut(duration: 0.16), value: isGalleryTargeted)
    }

    private var emptyPanoramicGallery: some View {
        VStack(spacing: 11) {
            VStack(spacing: 4) {
                Text(FileShelfStrings.emptyPanoramicHeadline)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isGalleryTargeted ? ShelfGlowColors.accentForeground : PacerPalette.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                ShelfFeatureBadge(
                    symbol: "arrow.down.circle",
                    label: FileShelfStrings.badgeDrop,
                    highlighted: isGalleryTargeted
                )
                ShelfFeatureBadge(
                    symbol: "arrow.up.right.square",
                    label: FileShelfStrings.badgeDragOut,
                    highlighted: false
                )
                ShelfFeatureBadge(
                    symbol: "dot.radiowaves.left.and.right",
                    label: FileShelfStrings.badgeAirDrop,
                    highlighted: false
                )
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var populatedPanoramicGallery: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(shelf.items) { item in
                    ShelfFileTile(item: item, shelf: shelf, accentColor: accentColor)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.90).combined(with: .opacity),
                            removal: .scale(scale: 0.86).combined(with: .opacity)
                        ))
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 10)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: shelf.items)
        }
    }

    private var galleryDropReleaseBadge: some View {
        VStack {
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(FileShelfStrings.dropReleaseHint)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(ShelfGlowColors.accentForeground)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule().fill(PacerPalette.surface.opacity(PacerPalette.light ? 0.72 : 0.56))
                    )
            }
            .overlay(Capsule().strokeBorder(ShelfGlowColors.accentForeground.opacity(0.45), lineWidth: 0.85))
            .padding(.bottom, 6)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: Drop Handling

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }

        let store = shelf
        let collector = DropURLCollector(count: fileProviders.count) { urls in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                store.add(urls: urls)
            }
        }

        for (index, provider) in fileProviders.enumerated() {
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                let decoded = data.flatMap { Self.decodeFileURL(from: $0) }
                Task { @MainActor in
                    collector.receive(decoded, at: index)
                }
            }
        }
        return true
    }

    private nonisolated static func decodeFileURL(from data: Data) -> URL? {
        if let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
            return url
        }
        if let string = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !string.isEmpty {
            if let url = URL(string: string), url.isFileURL {
                return url
            }
            if string.hasPrefix("/") {
                return URL(fileURLWithPath: string)
            }
        }
        return nil
    }
}

// MARK: - Zone 1 Action Pills

@MainActor
private struct ShelfActionPill: View {
    let symbol: String
    let title: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isHovered ? PacerPalette.primary : PacerPalette.secondary)
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background(isHovered ? PacerPalette.hover : PacerPalette.fill, in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    isHovered ? PacerPalette.overlay(PacerPalette.light ? 0.14 : 0.18) : PacerPalette.hairline,
                    lineWidth: 0.75
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

@MainActor
private struct ShelfAirDropPill: View {
    let title: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background(
                LinearGradient(
                    colors: [
                        ShelfGlowColors.airDropBlue.opacity(isHovered ? 1.0 : 0.92),
                        ShelfGlowColors.airDropViolet.opacity(isHovered ? 1.0 : 0.92)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(Color.white.opacity(isHovered ? 0.34 : 0.20), lineWidth: 0.75)
            )
            .shadow(
                color: ShelfGlowColors.airDropViolet.opacity(isHovered ? 0.42 : 0.24),
                radius: isHovered ? 7 : 4,
                y: 1
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

@MainActor
private struct ShelfClearIconButton: View {
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isHovered ? PacerPalette.danger : PacerPalette.tertiary)
                .frame(width: 25, height: 25)
                .background(
                    Circle().fill(
                        isHovered
                            ? PacerPalette.danger.opacity(PacerPalette.light ? 0.12 : 0.18)
                            : PacerPalette.fill
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        isHovered ? PacerPalette.danger.opacity(0.35) : PacerPalette.hairline,
                        lineWidth: 0.75
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Empty Feature Badge

@MainActor
private struct ShelfFeatureBadge: View {
    let symbol: String
    let label: String
    let highlighted: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(highlighted ? ShelfGlowColors.accentForeground : PacerPalette.tertiary)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(highlighted ? ShelfGlowColors.accentForeground : PacerPalette.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(
            PacerPalette.overlay(PacerPalette.light ? 0.045 : 0.055),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(
                highlighted ? ShelfGlowColors.accentForeground.opacity(0.45) : PacerPalette.hairline,
                lineWidth: 0.75
            )
        )
    }
}

// MARK: - Floating File Tile

@MainActor
private struct ShelfFileTile: View {
    let item: ShelfFileItem
    @ObservedObject var shelf: FileShelfStore
    let accentColor: Color

    @State private var isHovered = false
    @State private var copiedRecently = false
    @State private var copyResetTask: Task<Void, Never>?

    private var isMissing: Bool { !shelf.isDemo && !item.exists }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

        ZStack(alignment: .bottom) {
            VStack(spacing: 6) {
                Image(nsImage: fileIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 46, height: 46)
                    .shadow(
                        color: Color.black.opacity(PacerPalette.light ? 0.14 : 0.36),
                        radius: isHovered ? 6 : 4,
                        y: 2
                    )
                    .scaleEffect(isHovered ? 1.04 : 1.0)
                    .opacity(isMissing ? 0.45 : 1)

                VStack(spacing: 2) {
                    Text(item.fileName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isMissing ? PacerPalette.tertiary : PacerPalette.primary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.center)
                        .frame(height: 28, alignment: .top)

                    Text(isMissing ? FileShelfStrings.missingLabel : item.formattedSize)
                        .font(.system(size: 9.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(isMissing ? PacerPalette.attention : PacerPalette.tertiary)
                        .lineLimit(1)
                        .opacity(isHovered ? 0 : 1)
                        .frame(height: 14)
                }
            }
            .padding(.horizontal, 7)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .frame(width: 94, height: 136, alignment: .top)

            if isHovered {
                floatingMicroToolbar
                    .padding(.bottom, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
            }
        }
        .frame(width: 94, height: 136)
        .background(
            shape.fill(
                isHovered
                    ? PacerPalette.overlay(PacerPalette.light ? 0.055 : 0.085)
                    : .clear
            )
        )
        .overlay(
            shape.strokeBorder(
                isHovered ? PacerPalette.overlay(PacerPalette.light ? 0.11 : 0.15) : .clear,
                lineWidth: 0.75
            )
        )
        .contentShape(shape)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .onTapGesture(count: 2) {
            shelf.openFile(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
        .contextMenu {
            Button {
                shelf.openFile(item)
            } label: {
                Label(FileShelfStrings.openFile, systemImage: "arrow.up.forward.square")
            }
            .disabled(isMissing)

            Button {
                shelf.revealInFinder(item)
            } label: {
                Label(FileShelfStrings.revealInFinder, systemImage: "folder")
            }
            .disabled(isMissing)

            Button {
                shelf.shareViaAirDrop([item.url])
            } label: {
                Label(FileShelfStrings.airDropShort, systemImage: "dot.radiowaves.left.and.right")
            }
            .disabled(isMissing)

            Button {
                triggerCopyPath()
            } label: {
                Label(FileShelfStrings.copyPath, systemImage: "doc.on.doc")
            }

            Divider()

            Button(role: .destructive) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                    shelf.remove(item.id)
                }
            } label: {
                Label(FileShelfStrings.removeItem, systemImage: "xmark.circle")
            }
        }
        .help(item.path)
    }

    private var fileIcon: NSImage {
        NSWorkspace.shared.icon(forFile: item.path)
    }

    private var floatingMicroToolbar: some View {
        HStack(spacing: 1) {
            ShelfTileToolbarButton(
                symbol: "dot.radiowaves.left.and.right",
                help: FileShelfStrings.airDropShort,
                hoverTint: ShelfGlowColors.accentForeground,
                disabled: isMissing
            ) {
                shelf.shareViaAirDrop([item.url])
            }

            ShelfTileToolbarButton(
                symbol: "folder",
                help: FileShelfStrings.revealInFinder,
                hoverTint: PacerPalette.primary,
                disabled: isMissing
            ) {
                shelf.revealInFinder(item)
            }

            ShelfTileToolbarButton(
                symbol: copiedRecently ? "checkmark" : "doc.on.doc",
                help: copiedRecently ? FileShelfStrings.copiedPath : FileShelfStrings.copyPath,
                hoverTint: copiedRecently ? accentColor : PacerPalette.primary,
                activeTint: copiedRecently ? accentColor : nil
            ) {
                triggerCopyPath()
            }

            ShelfTileToolbarButton(
                symbol: "xmark",
                help: FileShelfStrings.removeItem,
                hoverTint: PacerPalette.danger
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                    shelf.remove(item.id)
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 22)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule().fill(PacerPalette.surface.opacity(PacerPalette.light ? 0.72 : 0.56))
                )
        }
        .overlay(
            Capsule().strokeBorder(
                PacerPalette.overlay(PacerPalette.light ? 0.14 : 0.18),
                lineWidth: 0.75
            )
        )
        .shadow(
            color: Color.black.opacity(PacerPalette.light ? 0.12 : 0.34),
            radius: 5,
            y: 2
        )
    }

    private func triggerCopyPath() {
        shelf.copyPath(item)
        copiedRecently = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            copiedRecently = false
        }
    }
}

@MainActor
private struct ShelfTileToolbarButton: View {
    let symbol: String
    let help: String
    let hoverTint: Color
    var activeTint: Color? = nil
    var disabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    private var iconTint: Color {
        if disabled { return PacerPalette.tertiary }
        if isHovered { return hoverTint }
        if let activeTint { return activeTint }
        return PacerPalette.secondary
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(iconTint)
                .frame(width: 19, height: 18)
                .background(
                    Circle().fill(
                        isHovered && !disabled
                            ? PacerPalette.overlay(PacerPalette.light ? 0.08 : 0.14)
                            : .clear
                    )
                )
                .contentShape(Circle())
                .opacity(disabled ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
