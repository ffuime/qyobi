import SwiftUI

/// グリッドの並び順・お気に入り（並び順込み）・隠したアプリを保存する。
final class PortalStore: ObservableObject {
    @Published var order: [String] { didSet { defaults.set(order, forKey: Keys.order) } }
    @Published var favorites: [String] { didSet { defaults.set(favorites, forKey: Keys.favorites) } }
    /// ホームと検索に出さないアプリ（リンクでは開ける）。隠したアプリはお気に入りからも外れる。
    @Published var hidden: [String] { didSet { defaults.set(hidden, forKey: Keys.hidden) } }

    private let defaults: UserDefaults

    private enum Keys {
        static let order = "portal.order"
        static let favorites = "portal.favorites"
        static let hidden = "portal.hidden"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let known = MiniAppRegistry.all.map(\.id)
        var savedOrder = (defaults.stringArray(forKey: Keys.order) ?? []).filter(known.contains)
        savedOrder += known.filter { !savedOrder.contains($0) }
        order = savedOrder
        let savedHidden = (defaults.stringArray(forKey: Keys.hidden) ?? []).filter(known.contains)
        hidden = savedHidden
        favorites = (defaults.stringArray(forKey: Keys.favorites) ?? [])
            .filter { known.contains($0) && !savedHidden.contains($0) }
    }

    /// 並び順どおりの全アプリ（隠したものも含む）
    var orderedApps: [MiniApp] { order.compactMap(MiniAppRegistry.app) }
    /// ホームと検索に出すアプリ
    var visibleApps: [MiniApp] { orderedApps.filter { !hidden.contains($0.id) } }
    var favoriteApps: [MiniApp] { favorites.compactMap(MiniAppRegistry.app) }

    func isFavorite(_ id: String) -> Bool { favorites.contains(id) }
    func isHidden(_ id: String) -> Bool { hidden.contains(id) }

    func toggleFavorite(_ id: String) {
        setFavorite([id], isOn: !isFavorite(id))
    }

    /// まとめて登録・解除する。登録時はグリッドの並び順で末尾に足す。隠したアプリは登録しない。
    func setFavorite(_ ids: Set<String>, isOn: Bool) {
        if isOn {
            favorites += order.filter { ids.contains($0) && !favorites.contains($0) && !hidden.contains($0) }
        } else {
            favorites.removeAll { ids.contains($0) }
        }
    }

    /// 隠す／表示する。隠すとお気に入りからも外れる。
    func setHidden(_ id: String, _ isOn: Bool) {
        if isOn {
            if !hidden.contains(id) { hidden.append(id) }
            favorites.removeAll { $0 == id }
        } else {
            hidden.removeAll { $0 == id }
        }
    }

    /// 並び順をアプリの登録順に戻す
    func resetOrder() {
        order = MiniAppRegistry.all.map(\.id)
    }

    func clearFavorites() {
        favorites = []
    }
}
