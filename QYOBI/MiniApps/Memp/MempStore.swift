import SwiftUI
import UIKit
import LocalAuthentication

// MARK: - 色

extension Color {
    /// Mempのテーマ色（#172d4e）
    static let mempNavy = Color(red: 0x17 / 255, green: 0x2d / 255, blue: 0x4e / 255)
    /// ダークモードでも見えるように明るくした紺
    static let mempNavyAdaptive = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.45, green: 0.58, blue: 0.80, alpha: 1)
            : UIColor(red: 0x17 / 255, green: 0x2d / 255, blue: 0x4e / 255, alpha: 1)
    })
}

// MARK: - データ

enum MempFolderColor: String, Codable, CaseIterable, Identifiable {
    case navy, blue, teal, green, yellow, orange, red, pink, purple, gray

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .navy: return .mempNavyAdaptive
        case .blue: return .blue
        case .teal: return .teal
        case .green: return .green
        case .yellow: return .yellow
        case .orange: return .orange
        case .red: return .red
        case .pink: return .pink
        case .purple: return .purple
        case .gray: return .gray
        }
    }
}

struct MempFolder: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var color: MempFolderColor
    var pinned = false
    var created = Date()
}

enum MempNoteTheme: String, Codable {
    case light, dark
}

/// メモ1件の情報。本文（書式つき）は別ファイルに保存し、ここには検索や一覧用の文字だけを持つ。
struct MempNote: Identifiable, Codable, Hashable {
    var id = UUID()
    var created = Date()
    var modified = Date()
    var folderID: UUID?
    var pinned = false
    var locked = false
    /// nil = アプリのテーマに合わせる
    var theme: MempNoteTheme?
    /// 本文の文字だけ（画像は除く）
    var text = ""
    var attachmentCount = 0

    /// 中身のある行（インデントやリストの記号を除く）
    private var contentLines: [String] {
        text.components(separatedBy: "\n")
            .map { MempText.stripPrefix($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 1行目がタイトル
    var title: String { contentLines.first ?? (attachmentCount > 0 ? "画像" : "新規メモ") }
    /// 2行目
    var subtitle: String { contentLines.dropFirst().first ?? (attachmentCount > 0 ? "画像" : "追加テキストなし") }
    /// サムネイル用：タイトルより後ろ
    var bodyPreview: String { contentLines.dropFirst().prefix(40).joined(separator: "\n") }
}

enum MempSortKey: String, CaseIterable, Identifiable {
    case modified, created, title
    var id: String { rawValue }
    var title: String {
        switch self {
        case .modified: return "更新日"
        case .created: return "作成日"
        case .title: return "タイトル"
        }
    }
}

enum MempLayout: String {
    case grid, list
}

enum MempGrouping: String, CaseIterable, Identifiable {
    case none, created, modified, title
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "なし"
        case .created: return "作成日"
        case .modified: return "更新日"
        case .title: return "タイトル"
        }
    }
}

struct MempSection: Identifiable {
    let id: String
    let title: String?
    let notes: [MempNote]
}

// MARK: - 保存

/// メモとフォルダを端末に保存する。
/// Application Support/Memp/index.json に一覧、notes/<id>.memp に本文、files/ に添付ファイル。
final class MempStore: ObservableObject {
    static let shared = MempStore()

    @Published private(set) var notes: [MempNote] = []
    @Published private(set) var folders: [MempFolder] = []

    let rootURL: URL
    var notesURL: URL { rootURL.appendingPathComponent("notes", isDirectory: true) }
    var filesURL: URL { rootURL.appendingPathComponent("files", isDirectory: true) }
    private var indexURL: URL { rootURL.appendingPathComponent("index.json") }

    private struct Index: Codable {
        var notes: [MempNote]
        var folders: [MempFolder]
    }

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        rootURL = base.appendingPathComponent("Memp", isDirectory: true)
        for url in [notesURL, filesURL] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        if let data = try? Data(contentsOf: indexURL),
           let index = try? JSONDecoder().decode(Index.self, from: data) {
            notes = index.notes
            folders = index.folders
        }
    }

    private func saveIndex() {
        let index = Index(notes: notes, folders: folders)
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func bodyURL(_ id: UUID) -> URL {
        notesURL.appendingPathComponent(id.uuidString + ".memp")
    }

    // MARK: 読む

    func note(_ id: UUID) -> MempNote? { notes.first { $0.id == id } }
    func folder(_ id: UUID) -> MempFolder? { folders.first { $0.id == id } }
    func count(in folderID: UUID) -> Int { notes.filter { $0.folderID == folderID }.count }

    /// ピン留めが上、あとは名前順
    var sortedFolders: [MempFolder] {
        folders.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    func loadBody(_ id: UUID) -> NSAttributedString? {
        guard let data = try? Data(contentsOf: bodyURL(id)) else { return nil }
        return MempText.unarchive(data)
    }

    // MARK: メモ

    @discardableResult
    func createNote(in folderID: UUID?) -> UUID {
        var note = MempNote()
        note.folderID = folderID
        notes.append(note)
        saveIndex()
        return note.id
    }

    func update(_ id: UUID, _ change: (inout MempNote) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        change(&notes[i])
        saveIndex()
    }

    /// 本文を保存し、一覧用の文字と更新日時を更新する。
    func saveBody(_ id: UUID, _ text: NSAttributedString) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        if let data = MempText.archive(text) {
            try? data.write(to: bodyURL(id), options: .atomic)
        }
        notes[i].text = MempText.plainText(text)
        notes[i].attachmentCount = MempText.imageCount(text)
        notes[i].modified = Date()
        saveIndex()
    }

    @discardableResult
    func duplicate(_ id: UUID) -> UUID? {
        guard let original = note(id) else { return nil }
        var copy = original
        copy.id = UUID()
        copy.created = Date()
        copy.modified = Date()
        copy.pinned = false
        try? FileManager.default.copyItem(at: bodyURL(id), to: bodyURL(copy.id))
        notes.append(copy)
        saveIndex()
        return copy.id
    }

    func delete(_ ids: Set<UUID>) {
        notes.removeAll { ids.contains($0.id) }
        for id in ids {
            try? FileManager.default.removeItem(at: bodyURL(id))
        }
        saveIndex()
    }

    func move(_ ids: Set<UUID>, to folderID: UUID?) {
        for i in notes.indices where ids.contains(notes[i].id) {
            notes[i].folderID = folderID
        }
        saveIndex()
    }

    /// ロックする。解除するときはFace ID（またはパスコード）を求める。
    func toggleLock(_ id: UUID) {
        guard let note = note(id) else { return }
        if note.locked {
            Task { @MainActor in
                if await MempLock.authenticate("メモのロックを解除します") {
                    self.update(id) { $0.locked = false }
                }
            }
        } else {
            update(id) { $0.locked = true }
        }
    }

    // MARK: フォルダ

    @discardableResult
    func addFolder(name: String, color: MempFolderColor) -> UUID {
        let folder = MempFolder(name: name, color: color)
        folders.append(folder)
        saveIndex()
        return folder.id
    }

    func updateFolder(_ id: UUID, _ change: (inout MempFolder) -> Void) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        change(&folders[i])
        saveIndex()
    }

    /// フォルダを消す。中のメモは消さず「フォルダなし」に戻す。
    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        for i in notes.indices where notes[i].folderID == id {
            notes[i].folderID = nil
        }
        saveIndex()
    }

    // MARK: 添付ファイル

    /// ファイルをMempの中にコピーし、保存した名前を返す。
    func storeFile(from url: URL) -> String? {
        let name = UUID().uuidString.prefix(8) + "-" + url.lastPathComponent
        let destination = filesURL.appendingPathComponent(String(name))
        do {
            try FileManager.default.copyItem(at: url, to: destination)
            return String(name)
        } catch {
            return nil
        }
    }

    // MARK: 並べ方

    static func sections(_ notes: [MempNote], sort: MempSortKey, ascending: Bool, grouping: MempGrouping) -> [MempSection] {
        let sorted = notes.sorted { a, b in
            let result: Bool
            switch sort {
            case .modified: result = a.modified < b.modified
            case .created: result = a.created < b.created
            case .title: result = a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
            return ascending ? result : !result
        }

        var result: [MempSection] = []
        let pinned = sorted.filter(\.pinned)
        let rest = sorted.filter { !$0.pinned }
        if !pinned.isEmpty {
            result.append(MempSection(id: "pinned", title: "ピン留め", notes: pinned))
        }

        guard grouping != .none else {
            if !rest.isEmpty {
                result.append(MempSection(id: "all", title: pinned.isEmpty ? nil : "メモ", notes: rest))
            }
            return result
        }

        var order: [String] = []
        var groups: [String: [MempNote]] = [:]
        var ranks: [String: Double] = [:]
        for note in rest {
            let (key, rank) = groupKey(note, grouping)
            if groups[key] == nil {
                order.append(key)
                ranks[key] = rank
            }
            groups[key, default: []].append(note)
        }
        if grouping == .title {
            order.sort { a, b in
                let r = a.localizedStandardCompare(b) == .orderedAscending
                return ascending ? r : !r
            }
        } else {
            // 新しい期間が上（昇順なら古い期間が上）
            order.sort { a, b in
                let r = (ranks[a] ?? 0) < (ranks[b] ?? 0)
                return ascending ? !r : r
            }
        }
        for key in order {
            result.append(MempSection(id: "g-" + key, title: key, notes: groups[key] ?? []))
        }
        return result
    }

    /// グループ名と並び順（小さいほど新しい）
    private static func groupKey(_ note: MempNote, _ grouping: MempGrouping) -> (String, Double) {
        switch grouping {
        case .title:
            let first = note.title.first.map { String($0).uppercased() } ?? "#"
            return (first, 0)
        case .created, .modified, .none:
            let date = grouping == .created ? note.created : note.modified
            let calendar = Calendar.current
            let now = Date()
            if calendar.isDateInToday(date) { return ("今日", 0) }
            if calendar.isDateInYesterday(date) { return ("昨日", 1) }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
            if days < 7 { return ("過去7日間", 2) }
            if days < 30 { return ("過去30日間", 3) }
            let c = calendar.dateComponents([.year, .month], from: date)
            let n = calendar.dateComponents([.year, .month], from: now)
            let monthsAgo = ((n.year ?? 0) * 12 + (n.month ?? 0)) - ((c.year ?? 0) * 12 + (c.month ?? 0))
            return ("\(c.year ?? 0)年\(c.month ?? 0)月", 4 + Double(monthsAgo))
        }
    }
}

// MARK: - ロック

enum MempLock {
    /// Face ID（使えなければパスコード）で確かめる。端末にパスコードがなければそのまま通す。
    static func authenticate(_ reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

// MARK: - 日付

enum MempDate {
    /// リスト用：今日は時刻、昨日は「昨日」、今年は月日、それより前は年月日
    static func short(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "昨日" }
        if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            return date.formatted(.dateTime.month().day())
        }
        return date.formatted(date: .numeric, time: .omitted)
    }

    /// グリッド用：日付と時刻
    static func full(_ date: Date) -> String {
        date.formatted(date: .numeric, time: .shortened)
    }
}
