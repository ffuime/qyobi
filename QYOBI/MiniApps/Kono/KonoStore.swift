import SwiftUI

/// カテゴリ（リスト）。色は "#RRGGBB"。
struct KonoCategory: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var color: String
}

/// 優先順位。リストではチェックボックスの色と「!」の数で示す。
enum KonoPriority: Int, Codable, CaseIterable, Identifiable, Comparable {
    case none = 0
    case lowest
    case low
    case medium
    case high
    case highest

    var id: Int { rawValue }

    /// 詳細設定のメニューの並び（最高から）
    static let menuOrder: [KonoPriority] = [.highest, .high, .medium, .low, .lowest, .none]

    var label: String {
        switch self {
        case .none: return "なし"
        case .lowest: return "最低"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        case .highest: return "最高"
        }
    }

    /// 「!」の数（最低は色だけ）
    var marks: String {
        switch self {
        case .none, .lowest: return ""
        case .low: return "!"
        case .medium: return "!!"
        case .high: return "!!!"
        case .highest: return "!!!!"
        }
    }

    var color: Color? {
        switch self {
        case .none: return nil
        case .lowest: return Color(konoHex: "#8E8E93")
        case .low: return Color(konoHex: "#007AFF")
        case .medium: return Color(konoHex: "#E6A800")
        case .high: return Color(konoHex: "#FF9500")
        case .highest: return Color(konoHex: "#FF3B30")
        }
    }

    static func < (a: KonoPriority, b: KonoPriority) -> Bool { a.rawValue < b.rawValue }
}

struct KonoTodo: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    /// nil はカテゴリなし（「すべて」にだけ出る）。サブタスクは親と同じ。
    var categoryID: UUID?
    var done = false
    var doneAt: Date?
    var created = Date()

    // 詳細設定
    var memo = ""
    /// 期限。hasTime が false なら日付だけ。
    var due: Date?
    var dueHasTime = false
    var urgent = false
    var tags: [String] = []
    var priority = KonoPriority.none
    /// サブタスクなら親のID
    var parentID: UUID?
    /// サブタスクを畳んでいる
    var collapsed = false

    init(text: String, categoryID: UUID? = nil, parentID: UUID? = nil) {
        self.text = text
        self.categoryID = categoryID
        self.parentID = parentID
    }

    // 前のバージョンのデータ（項目が足りない）も読めるようにする
    enum CodingKeys: String, CodingKey {
        case id, text, categoryID, done, doneAt, created
        case memo, due, dueHasTime, urgent, tags, priority, parentID, collapsed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        memo = try c.decodeIfPresent(String.self, forKey: .memo) ?? ""
        due = try c.decodeIfPresent(Date.self, forKey: .due)
        dueHasTime = try c.decodeIfPresent(Bool.self, forKey: .dueHasTime) ?? false
        urgent = try c.decodeIfPresent(Bool.self, forKey: .urgent) ?? false
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        priority = try c.decodeIfPresent(KonoPriority.self, forKey: .priority) ?? .none
        parentID = try c.decodeIfPresent(UUID.self, forKey: .parentID)
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
    }

    /// 期限を過ぎている（日付だけのときは、その日が終わったら）
    var overdue: Bool {
        guard let due, !done else { return false }
        if dueHasTime { return due < Date() }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: due)) ?? due
        return end <= Date()
    }

    /// 「12/24」「12/24 18:00」、今年でなければ「2027/1/5」
    var dueText: String? {
        guard let due else { return nil }
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: due) == cal.component(.year, from: Date())
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = (sameYear ? "M/d" : "yyyy/M/d") + (dueHasTime ? " H:mm" : "")
        return formatter.string(from: due)
    }

    /// タグを「#a #b」の形で
    var tagText: String {
        tags.map { "#" + $0 }.joined(separator: " ")
    }
}

/// どのタブか。「すべて」か、カテゴリ1つ。
enum KonoFilter: Hashable {
    case all
    case category(UUID)
}

/// 期限での絞り込み
enum KonoDueFilter: String, CaseIterable, Identifiable {
    case today
    case week
    case overdue

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "今日まで"
        case .week: return "今週まで"
        case .overdue: return "期限切れ"
        }
    }
}

/// 右上の「絞り込み」。いくつでも同時に選べる（選んだ条件をすべて満たすものを出す）。
struct KonoFilterOptions: Equatable {
    var tags: Set<String> = []
    var priorities: Set<KonoPriority> = []
    var urgentOnly = false
    var due: Set<KonoDueFilter> = []

    var isActive: Bool {
        !tags.isEmpty || !priorities.isEmpty || urgentOnly || !due.isEmpty
    }

    /// このToDo自身が条件に合うか
    func matches(_ todo: KonoTodo) -> Bool {
        if !tags.isEmpty && tags.isDisjoint(with: todo.tags) { return false }
        if !priorities.isEmpty && !priorities.contains(todo.priority) { return false }
        if urgentOnly && !todo.urgent { return false }
        if !due.isEmpty {
            guard let date = todo.due else { return false }
            let cal = Calendar.current
            let ok = due.contains { filter in
                switch filter {
                case .today:
                    return date < (cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date())
                case .week:
                    return date < (cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: Date())) ?? Date())
                case .overdue:
                    return todo.overdue
                }
            }
            if !ok { return false }
        }
        return true
    }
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

    /// これまでに使ったタグ（名前順）
    var allTags: [String] {
        Array(Set(todos.flatMap(\.tags))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: ToDo

    func todo(_ id: UUID) -> KonoTodo? {
        todos.first { $0.id == id }
    }

    func children(of id: UUID) -> [KonoTodo] {
        todos.filter { $0.parentID == id }.sorted { $0.created < $1.created }
    }

    func matches(_ todo: KonoTodo, _ filter: KonoFilter) -> Bool {
        switch filter {
        case .all: return true
        case .category(let id): return todo.categoryID == id
        }
    }

    /// 絞り込みに合うか（そのToDoか、サブタスクのどれかが合えばよい）
    func matches(_ todo: KonoTodo, _ options: KonoFilterOptions) -> Bool {
        guard options.isActive else { return true }
        return options.matches(todo) || children(of: todo.id).contains { options.matches($0) }
    }

    /// まだのToDo（チェックした直後のものも3秒間は含む）。サブタスクは含まない。
    func open(in filter: KonoFilter, options: KonoFilterOptions = KonoFilterOptions()) -> [KonoTodo] {
        todos
            .filter { $0.parentID == nil && matches($0, filter) && (!$0.done || lingering.contains($0.id)) && matches($0, options) }
            .sorted { $0.created < $1.created }
    }

    /// 実行済み（チェックを外した直後のものも3秒間は含む）。新しく終えた順。
    func finished(in filter: KonoFilter) -> [KonoTodo] {
        todos
            .filter { $0.parentID == nil && matches($0, filter) && ($0.done || lingering.contains($0.id)) }
            .sorted { ($0.doneAt ?? $0.created) > ($1.doneAt ?? $1.created) }
    }

    func openCount(_ filter: KonoFilter) -> Int {
        todos.filter { $0.parentID == nil && matches($0, filter) && !$0.done }.count
    }

    func finishedCount(_ filter: KonoFilter) -> Int {
        todos.filter { $0.parentID == nil && matches($0, filter) && $0.done }.count
    }

    /// 検索：タイトル・メモ・タグ。サブタスクも含め、全カテゴリから。
    func search(_ query: String) -> [KonoTodo] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let word = q.hasPrefix("#") ? String(q.dropFirst()) : q
        return todos
            .filter { todo in
                !todo.text.isEmpty && (
                    todo.text.localizedCaseInsensitiveContains(q)
                        || todo.memo.localizedCaseInsensitiveContains(q)
                        || todo.tags.contains { $0.localizedCaseInsensitiveContains(word) }
                )
            }
            .sorted { ($0.done ? 1 : 0, $0.created) < ($1.done ? 1 : 0, $1.created) }
    }

    @discardableResult
    func add(in filter: KonoFilter) -> UUID {
        var todo = KonoTodo(text: "")
        if case .category(let id) = filter { todo.categoryID = id }
        todos.append(todo)
        save()
        return todo.id
    }

    /// サブタスクを足す（親は開く）
    @discardableResult
    func addChild(to parentID: UUID, text: String = "") -> UUID {
        let parent = todo(parentID)
        let child = KonoTodo(text: text, categoryID: parent?.categoryID, parentID: parentID)
        todos.append(child)
        if let index = todos.firstIndex(where: { $0.id == parentID }) {
            todos[index].collapsed = false
        }
        save()
        return child.id
    }

    func update(_ todo: KonoTodo) {
        guard let index = todos.firstIndex(where: { $0.id == todo.id }) else {
            todos.append(todo)
            save()
            return
        }
        let movedCategory = todos[index].categoryID != todo.categoryID
        todos[index] = todo
        if movedCategory {
            for i in todos.indices where todos[i].parentID == todo.id {
                todos[i].categoryID = todo.categoryID
            }
        }
        save()
    }

    /// 詳細設定の保存：本体とサブタスク（足したもの・変えたもの・消したもの）
    func save(_ todo: KonoTodo, children: [KonoTodo]) {
        update(todo)
        let keep = Set(children.map(\.id))
        todos.removeAll { $0.parentID == todo.id && !keep.contains($0.id) }
        for var child in children {
            child.parentID = todo.id
            child.categoryID = todo.categoryID
            if child.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                todos.removeAll { $0.id == child.id }
                continue
            }
            if let index = todos.firstIndex(where: { $0.id == child.id }) {
                todos[index] = child
            } else {
                todos.append(child)
            }
        }
        save()
    }

    func setText(_ id: UUID, _ text: String) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].text != text else { return }
        todos[index].text = text
        save()
    }

    func toggleCollapsed(_ id: UUID) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].collapsed.toggle()
        save()
    }

    func move(_ id: UUID, to categoryID: UUID?) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].categoryID = categoryID
        for i in todos.indices where todos[i].parentID == id {
            todos[i].categoryID = categoryID
        }
        save()
    }

    /// 消す（サブタスクも一緒に）
    func delete(_ id: UUID) {
        todos.removeAll { $0.id == id || $0.parentID == id }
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
        let ids = Set(todos.filter { $0.parentID == nil && matches($0, filter) && $0.done }.map(\.id))
        todos.removeAll { ids.contains($0.id) || ($0.parentID.map(ids.contains) ?? false) }
        save()
    }

    /// チェックを付ける・外す。3秒間はもとのリストに残し、もう一度押せば取り消せる。
    /// サブタスクがすべてチェックされたら、親にもチェックが付く。
    func toggle(_ id: UUID) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        let undo = lingering.contains(id)
        todos[index].done.toggle()
        todos[index].doneAt = todos[index].done ? Date() : nil
        let todo = todos[index]
        if undo {
            // 3秒以内にもう一度押した：取り消し
            lingering.remove(id)
            lingerTokens[id] = nil
        } else {
            linger(id)
        }

        if let parentID = todo.parentID, let p = todos.firstIndex(where: { $0.id == parentID }) {
            let siblings = todos.filter { $0.parentID == parentID }
            if todo.done, !todos[p].done, siblings.allSatisfy(\.done) {
                todos[p].done = true
                todos[p].doneAt = Date()
                linger(parentID)
            } else if !todo.done, todos[p].done {
                todos[p].done = false
                todos[p].doneAt = nil
                linger(parentID)
            }
        }
        save()
    }

    private func linger(_ id: UUID) {
        lingering.insert(id)
        let token = UUID()
        lingerTokens[id] = token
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
