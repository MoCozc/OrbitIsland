import Foundation

struct TodoItem: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var isCompleted: Bool
    var createdAt: Date
    var completedAt: Date?

    init(id: UUID = UUID(), title: String, isCompleted: Bool = false, createdAt: Date = Date(), completedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
    }
}

@MainActor
final class TodoStore: ObservableObject {
    static let enabledKey = "widgetTodoEnabled"
    static let showCompletedKey = "widgetTodoShowCompleted"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            onChange?()
        }
    }
    @Published var showsCompleted: Bool {
        didSet {
            defaults.set(showsCompleted, forKey: Self.showCompletedKey)
            onChange?()
        }
    }
    @Published private(set) var items: [TodoItem] = []

    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private let fileURL: URL?
    private let demo: Bool

    var openCount: Int { items.filter { !$0.isCompleted }.count }
    var completedCount: Int { items.filter(\.isCompleted).count }

    /// Open items newest-first, followed by completed items (if shown).
    var displayedItems: [TodoItem] {
        let open = items.filter { !$0.isCompleted }.sorted { $0.createdAt > $1.createdAt }
        guard showsCompleted else { return open }
        let done = items.filter(\.isCompleted).sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
        return open + done
    }

    init(defaults: UserDefaults = .standard, fileURL: URL? = nil, demo: Bool = false) {
        self.defaults = defaults
        self.demo = demo
        self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        self.showsCompleted = defaults.object(forKey: Self.showCompletedKey) as? Bool ?? true
        if demo {
            self.fileURL = nil
            self.items = [
                TodoItem(title: "检查音乐与歌词同步效果", isCompleted: false, createdAt: Date()),
                TodoItem(title: "查看今日天气和出行安排", isCompleted: false, createdAt: Date().addingTimeInterval(-60)),
                TodoItem(title: "打包 OrbitIsland·环屿", isCompleted: true, createdAt: Date().addingTimeInterval(-120), completedAt: Date())
            ]
        } else {
            let resolvedURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("CodexPacerIsland/todos.json")
            self.fileURL = resolvedURL
            self.items = Self.load(from: resolvedURL)
        }
    }

    @discardableResult
    func add(_ rawTitle: String) -> TodoItem? {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let item = TodoItem(title: title)
        items.insert(item, at: 0)
        persist()
        onChange?()
        return item
    }

    func toggle(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isCompleted.toggle()
        items[idx].completedAt = items[idx].isCompleted ? Date() : nil
        persist()
        onChange?()
    }

    func update(_ id: UUID, title rawTitle: String) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].title = title
        persist()
        onChange?()
    }

    func delete(_ id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        persist()
        onChange?()
    }

    func clearCompleted() {
        guard items.contains(where: \.isCompleted) else { return }
        items.removeAll(where: \.isCompleted)
        persist()
        onChange?()
    }

    private func persist() {
        guard !demo, let fileURL else { return }
        let folder = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private static func load(from url: URL) -> [TodoItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([TodoItem].self, from: data)) ?? []
    }
}
