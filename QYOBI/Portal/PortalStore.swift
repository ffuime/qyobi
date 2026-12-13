import SwiftUI

/// グリッドの並び順とお気に入り（並び順込み）を保存する。
final class PortalStore: ObservableObject {
    @Published var order: [String] { didSet { defaults.set(order, forKey: Keys.order) } }
    @Published var favorites: [String] { didSet { defaults.set(favorites, forKey: Keys.favorites) } }

    private let defaults: UserDefaults

    private enum Keys {
        static let order = "portal.order"
        static let favorites = "portal.favorites"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let known = MiniAppRegistry.all.map(\.id)
        var savedOrder = (defaults.stringArray(forKey: Keys.order) ?? []).filter(known.contains)
        savedOrder += known.filter { !savedOrder.contains($0) }
        order = savedOrder
        favorites = (defaults.stringArray(forKey: Keys.favorites) ?? []).filter(known.contains)
    }

    var orderedApps: [MiniApp] { order.compactMap(MiniAppRegistry.app) }
    var favoriteApps: [MiniApp] { favorites.compactMap(MiniAppRegistry.app) }

    func isFavorite(_ id: String) -> Bool { favorites.contains(id) }

    func toggleFavorite(_ id: String) {
        setFavorite([id], isOn: !isFavorite(id))
    }

    /// まとめて登録・解除する。登録時はグリッドの並び順で末尾に足す。
    func setFavorite(_ ids: Set<String>, isOn: Bool) {
        if isOn {
            favorites += order.filter { ids.contains($0) && !favorites.contains($0) }
        } else {
            favorites.removeAll { ids.contains($0) }
        }
    }
}
