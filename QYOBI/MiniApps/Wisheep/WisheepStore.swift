import SwiftUI
import UIKit

extension Color {
    /// Wisheepのブランドカラー（アイコンのクリップボードの青 #A3BFF2）
    static let wisheep = Color(red: 0xA3 / 255, green: 0xBF / 255, blue: 0xF2 / 255)
    /// ひつじの線の色 #5F5555。青の上にのせる記号に使う（白だと薄くて見えにくい）
    static let wisheepInk = Color(red: 0x5F / 255, green: 0x55 / 255, blue: 0x55 / 255)
}

// MARK: - データ

/// ほしいもの1つ。`purchasedAt` が入っていれば購入済み。
struct WisheepItem: Identifiable, Codable, Hashable {
    static let priorityRange = -5...5

    var id = UUID()
    var name: String
    var price: Int?
    var categoryID: UUID?
    var url = ""
    var priority = 0
    var memo = ""
    /// Documents/Wisheep/images の中のファイル名
    var imageName: String?
    var createdAt = Date()
    var purchasedAt: Date?

    init(name: String) {
        self.name = name
    }

    // 項目を足しても古いデータを読めるように decodeIfPresent で読む
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        price = try c.decodeIfPresent(Int.self, forKey: .price)
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        memo = try c.decodeIfPresent(String.self, forKey: .memo) ?? ""
        imageName = try c.decodeIfPresent(String.self, forKey: .imageName)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        purchasedAt = try c.decodeIfPresent(Date.self, forKey: .purchasedAt)
    }

    var priceText: String? {
        price.map { "¥" + $0.formatted(.number.grouping(.automatic)) }
    }

    /// 開けるURL。「https://」が抜けていれば補う。
    var link: URL? {
        let text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let full = text.contains("://") ? text : "https://" + text
        guard let link = URL(string: full), let scheme = link.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return link
    }
}

struct WisheepCategory: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
}

// MARK: - 表示の設定

enum WisheepTab: Hashable {
    case wish
    case purchased
}

enum WisheepLayout: String {
    case grid
    case list
}

/// 画像の大きさ。グリッドでは列の数、リストでは左の画像の大きさ。
enum WisheepImageSize: String, CaseIterable, Identifiable {
    case large
    case medium
    case small

    var id: String { rawValue }

    var label: String {
        switch self {
        case .large: return "大"
        case .medium: return "中"
        case .small: return "小"
        }
    }

    var columns: Int {
        switch self {
        case .large: return 1
        case .medium: return 2
        case .small: return 3
        }
    }

    var rowSide: CGFloat {
        switch self {
        case .large: return 104
        case .medium: return 72
        case .small: return 48
        }
    }
}

enum WisheepSort: String, CaseIterable, Identifiable {
    case purchasedNewest
    case priorityHigh
    case priorityLow
    case name
    case category

    var id: String { rawValue }

    var label: String {
        switch self {
        case .purchasedNewest: return "購入日が新しい順"
        case .priorityHigh: return "優先度が高い順"
        case .priorityLow: return "優先度が低い順"
        case .name: return "あいうえお順"
        case .category: return "カテゴリ別"
        }
    }

    static func options(for tab: WisheepTab) -> [WisheepSort] {
        tab == .purchased ? allCases : allCases.filter { $0 != .purchasedNewest }
    }
}

struct WisheepFilter: Equatable {
    /// 空なら全部。`nil` は「カテゴリなし」
    var categories: Set<UUID?> = []
    var minPriority = WisheepItem.priorityRange.lowerBound
    var maxPriority = WisheepItem.priorityRange.upperBound
    var minPrice: Int?
    var maxPrice: Int?

    var isActive: Bool { self != WisheepFilter() }

    func matches(_ item: WisheepItem) -> Bool {
        if !categories.isEmpty && !categories.contains(item.categoryID) { return false }
        if item.priority < minPriority || item.priority > maxPriority { return false }
        if minPrice != nil || maxPrice != nil {
            // 価格でしぼるときは、価格のないものは出さない
            guard let price = item.price else { return false }
            if let minPrice, price < minPrice { return false }
            if let maxPrice, price > maxPrice { return false }
        }
        return true
    }
}

/// 一覧のひとまとまり。カテゴリ別のときだけ見出しが付く。
struct WisheepGroup: Identifiable {
    let id: String
    let title: String?
    let items: [WisheepItem]
}

// MARK: - 保存

@MainActor
final class WisheepStore: ObservableObject {
    static let shared = WisheepStore()

    @Published private(set) var items: [WisheepItem] = []
    @Published private(set) var categories: [WisheepCategory] = []

    private struct Snapshot: Codable {
        var items: [WisheepItem]
        var categories: [WisheepCategory]
    }

    private let fileURL = WisheepImages.root.appendingPathComponent("wisheep.json")

    private init() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        items = saved.items
        categories = saved.categories
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Snapshot(items: items, categories: categories)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: 読む

    func item(_ id: UUID) -> WisheepItem? {
        items.first { $0.id == id }
    }

    func categoryName(_ id: UUID?) -> String? {
        guard let id else { return nil }
        return categories.first { $0.id == id }?.name
    }

    func items(in tab: WisheepTab) -> [WisheepItem] {
        items.filter { ($0.purchasedAt != nil) == (tab == .purchased) }
    }

    func groups(in tab: WisheepTab, sort: WisheepSort, filter: WisheepFilter) -> [WisheepGroup] {
        let shown = items(in: tab).filter(filter.matches)
        guard !shown.isEmpty else { return [] }
        guard sort == .category else {
            return [WisheepGroup(id: "all", title: nil, items: sorted(shown, by: sort))]
        }
        var groups = categories.map { category in
            WisheepGroup(
                id: category.id.uuidString,
                title: category.name,
                items: sorted(shown.filter { $0.categoryID == category.id }, by: .priorityHigh)
            )
        }
        groups.append(WisheepGroup(
            id: "none",
            title: "カテゴリなし",
            items: sorted(shown.filter { categoryName($0.categoryID) == nil }, by: .priorityHigh)
        ))
        return groups.filter { !$0.items.isEmpty }
    }

    private func sorted(_ list: [WisheepItem], by sort: WisheepSort) -> [WisheepItem] {
        list.sorted { a, b in
            switch sort {
            case .priorityHigh, .category:
                if a.priority != b.priority { return a.priority > b.priority }
            case .priorityLow:
                if a.priority != b.priority { return a.priority < b.priority }
            case .name:
                let order = a.name.localizedStandardCompare(b.name)
                if order != .orderedSame { return order == .orderedAscending }
            case .purchasedNewest:
                let left = a.purchasedAt ?? .distantPast
                let right = b.purchasedAt ?? .distantPast
                if left != right { return left > right }
            }
            // 同じときは新しく追加したものが先
            return a.createdAt > b.createdAt
        }
    }

    /// 商品名・メモ・カテゴリ名から探す
    func search(_ query: String, in tab: WisheepTab) -> [WisheepItem] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let hits = items(in: tab).filter { item in
            item.name.localizedStandardContains(text)
                || item.memo.localizedStandardContains(text)
                || (categoryName(item.categoryID)?.localizedStandardContains(text) ?? false)
        }
        return sorted(hits, by: tab == .purchased ? .purchasedNewest : .priorityHigh)
    }

    // MARK: 書く

    func upsert(_ item: WisheepItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            if let old = items[i].imageName, old != item.imageName { WisheepImages.delete(old) }
            items[i] = item
        } else {
            items.append(item)
        }
        save()
    }

    func delete(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        if let name = items[i].imageName { WisheepImages.delete(name) }
        items.remove(at: i)
        save()
    }

    func setPurchased(_ purchased: Bool, for id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].purchasedAt = purchased ? Date() : nil
        save()
    }

    @discardableResult
    func addCategory(_ name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // 同じ名前があればそれを使う
        if let same = categories.first(where: { $0.name == trimmed }) { return same.id }
        let category = WisheepCategory(name: trimmed)
        categories.append(category)
        save()
        return category.id
    }

    func renameCategory(_ id: UUID, to name: String) {
        guard let i = categories.firstIndex(where: { $0.id == id }), categories[i].name != name else { return }
        categories[i].name = name
        save()
    }

    func moveCategories(from source: IndexSet, to destination: Int) {
        categories.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// 中の商品は「カテゴリなし」になる
    func deleteCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
        for i in items.indices where items[i].categoryID == id {
            items[i].categoryID = nil
        }
        save()
    }
}

// MARK: - 画像

/// 商品の画像。Documents/Wisheep/images にJPEGで置く。
enum WisheepImages {
    static let root: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("Wisheep", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: url.appendingPathComponent("images", isDirectory: true),
            withIntermediateDirectories: true
        )
        return url
    }()

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        return cache
    }()

    private static func url(_ name: String) -> URL {
        root.appendingPathComponent("images", isDirectory: true).appendingPathComponent(name)
    }

    static func cached(_ name: String) -> UIImage? {
        cache.object(forKey: name as NSString)
    }

    static func load(_ name: String) async -> UIImage? {
        if let hit = cached(name) { return hit }
        let path = url(name).path
        let image = await Task.detached(priority: .userInitiated) {
            UIImage(contentsOfFile: path)?.preparingForDisplay()
        }.value
        if let image { cache.setObject(image, forKey: name as NSString) }
        return image
    }

    /// 長い辺を1200pxまでに縮める。透明なところは白にする。
    static func shrink(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let fit = min(1, 1200 / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: max(1, pixels.width * fit), height: max(1, pixels.height * fit))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func save(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: url(name), options: .atomic)
        } catch {
            return nil
        }
        cache.setObject(image, forKey: name as NSString)
        return name
    }

    static func delete(_ name: String) {
        cache.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(at: url(name))
    }
}
