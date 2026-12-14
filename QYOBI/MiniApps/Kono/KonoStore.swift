import SwiftUI

/// カテゴリ（リスト）。色は "#RRGGBB"。
struct KonoCategory: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var color: String
}

struct KonoTodo: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    /// nil はカテゴリなし（「すべて」にだけ出る）
    var categoryID: UUID?
    var done = false
    var doneAt: Date?
    var created = Date()
}

/// どのタブか。「すべて」か、カテゴリ1つ。
enum KonoFilter: Hashable {
    case all
    case category(UUID)
}

/// ToDoとカテゴリを持ち、Application Support/Kono/data.json に保存する。
final class KonoStore: ObservableObject {
    static let shared = KonoStore()

    static let brand = "#E26239"
    static let colors = [
        "#E26239", "#FF4A4B", "#FF9500", "#FFCC00", "#34C759", "#00C7BE",
        "#30B0C7", "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#8E8E93",
    ]

    @Published private(set) var categories: [KonoCategory] = []
    @Published private(set) var todos: [KonoTodo] = []
    /// チェック（または外した）直後で、3秒間はもとのリストに残しているもの
    @Published private(set) var lingering: Set<UUID> = []
    /// 3秒後に外すときの目印（あいだに押し直されたら外さない）
    private var lingerTokens: [UUID: UUID] = [:]

    private struct SaveData: Codable {
        var categories: [KonoCategory]
        var todos: [KonoTodo]
    }

    private let dataURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Kono", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        dataURL = folder.appendingPathComponent("data.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: dataURL),
              let saved = try? JSONDecoder().decode(SaveData.self, from: data) else { return }
        categories = saved.categories
        todos = saved.todos
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(SaveData(categories: categories, todos: todos)) else { return }
        try? data.write(to: dataURL, options: .atomic)
    }

    // MARK: カテゴリ

    func category(_ id: UUID?) -> KonoCategory? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    func upsert(_ category: KonoCategory) {
        if let index = categories.firstIndex(where: { $0.id == category.id }) {
            categories[index] = category
        } else {
            categories.append(category)
        }
        save()
    }

    /// カテゴリを消す。中のToDoはカテゴリなしになる。
    func deleteCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
        for index in todos.indices where todos[index].categoryID == id {
            todos[index].categoryID = nil
        }
        save()
    }

    func name(of filter: KonoFilter) -> String {
        switch filter {
        case .all: return "すべて"
        case .category(let id): return category(id)?.name ?? ""
        }
    }

    func color(of filter: KonoFilter) -> Color {
        switch filter {
        case .all: return Color(konoHex: Self.brand)
        case .category(let id): return Color(konoHex: category(id)?.color ?? Self.brand)
        }
    }

    var filters: [KonoFilter] {
        [.all] + categories.map { .category($0.id) }
    }

    // MARK: ToDo

    func todo(_ id: UUID) -> KonoTodo? {
        todos.first { $0.id == id }
    }

    func matches(_ todo: KonoTodo, _ filter: KonoFilter) -> Bool {
        switch filter {
        case .all: return true
        case .category(let id): return todo.categoryID == id
        }
    }

    /// まだのToDo（チェックした直後のものも3秒間は含む）
    func open(in filter: KonoFilter) -> [KonoTodo] {
        todos
            .filter { matches($0, filter) && (!$0.done || lingering.contains($0.id)) }
            .sorted { $0.created < $1.created }
    }

    /// 実行済み（チェックを外した直後のものも3秒間は含む）。新しく終えた順。
    func finished(in filter: KonoFilter) -> [KonoTodo] {
        todos
            .filter { matches($0, filter) && ($0.done || lingering.contains($0.id)) }
            .sorted { ($0.doneAt ?? $0.created) > ($1.doneAt ?? $1.created) }
    }

    func openCount(_ filter: KonoFilter) -> Int {
        todos.filter { matches($0, filter) && !$0.done }.count
    }

    func finishedCount(_ filter: KonoFilter) -> Int {
        todos.filter { matches($0, filter) && $0.done }.count
    }

    @discardableResult
    func add(in filter: KonoFilter) -> UUID {
        var todo = KonoTodo(text: "")
        if case .category(let id) = filter { todo.categoryID = id }
        todos.append(todo)
        save()
        return todo.id
    }

    func setText(_ id: UUID, _ text: String) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].text != text else { return }
        todos[index].text = text
        save()
    }

    func move(_ id: UUID, to categoryID: UUID?) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].categoryID = categoryID
        save()
    }

    func delete(_ id: UUID) {
        todos.removeAll { $0.id == id }
        lingering.remove(id)
        save()
    }

    /// 空のまま編集を終えたものは消す
    func removeIfEmpty(_ id: UUID) {
        guard let todo = todo(id), todo.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        delete(id)
    }

    /// 実行済みをまとめて消す
    func deleteFinished(in filter: KonoFilter) {
        todos.removeAll { matches($0, filter) && $0.done }
        save()
    }

    /// チェックを付ける・外す。3秒間はもとのリストに残し、もう一度押せば取り消せる。
    func toggle(_ id: UUID) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        if lingering.contains(id) {
            // 3秒以内にもう一度押した：取り消し
            todos[index].done.toggle()
            todos[index].doneAt = todos[index].done ? Date() : nil
            lingering.remove(id)
            lingerTokens[id] = nil
            save()
            return
        }
        todos[index].done.toggle()
        todos[index].doneAt = todos[index].done ? Date() : nil
        lingering.insert(id)
        let token = UUID()
        lingerTokens[id] = token
        save()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard self.lingerTokens[id] == token else { return }
            self.lingerTokens[id] = nil
            withAnimation(.snappy) { _ = self.lingering.remove(id) }
        }
    }
}

extension Color {
    /// "#RRGGBB" から
    init(konoHex hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xE26239
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static let kono = Color(konoHex: KonoStore.brand)
}
