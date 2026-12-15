import SwiftUI

/// 開いているアプリと、ホームの検索語。ディープリンクもここで受ける。
///
/// - qyobi://            … ホーム
/// - qyobi://<アプリid>  … そのアプリを開く（例: qyobi://flicul）
/// - qyobi://search?q=語 … ホームを検索語入りで開く
final class AppRouter: ObservableObject {
    static let scheme = "qyobi"

    enum Keys {
        /// 起動時に前回のアプリを開く（設定）
        static let reopenLast = "app.reopenLast"
        /// 最後に開いていたアプリ（ホームに戻っていたら空）
        static let lastApp = "app.lastApp"
    }

    /// 開いているアプリ。ホームのNavigationStackに標準のpushで積まれる。
    @Published var path: [String] = [] {
        didSet { UserDefaults.standard.set(path.first ?? "", forKey: Keys.lastApp) }
    }
    @Published var searchQuery = ""

    init() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Keys.reopenLast),
           let id = defaults.string(forKey: Keys.lastApp),
           MiniAppRegistry.app(id) != nil {
            path = [id]
        }
    }

    static func link(for appID: String) -> URL {
        URL(string: "\(scheme)://\(appID)")!
    }

    /// アプリを開く（push）。
    func open(_ appID: String) {
        guard MiniAppRegistry.app(appID) != nil else { return }
        path.append(appID)
    }

    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return }
        let target = (url.host(percentEncoded: false) ?? "").lowercased()

        switch target {
        case "", "home", "apps", "widgets":
            // widgets は廃止したタブ。古いリンクはホームを開く
            path = []
        case "search":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            searchQuery = components?.queryItems?.first { $0.name == "q" }?.value ?? ""
            path = []
        default:
            guard MiniAppRegistry.app(target) != nil else { return }
            path = [target]
        }
    }
}
