import SwiftUI

enum RootTab: Hashable {
    case apps
    case widgets
    case search
}

/// タブと、各タブのナビゲーション（開いているアプリ）の状態。ディープリンクもここで受ける。
///
/// - qyobi://            … アプリタブのトップ
/// - qyobi://<アプリid>  … そのアプリを開く（例: qyobi://flicul）
/// - qyobi://widgets     … ウィジェットタブ
/// - qyobi://search?q=語 … 検索タブを語句入りで開く
final class AppRouter: ObservableObject {
    static let scheme = "qyobi"

    @Published var tab: RootTab = .apps
    /// タブごとのナビゲーション。アプリは標準のpush遷移で開く。
    @Published var appsPath: [String] = []
    @Published var widgetsPath: [String] = []
    @Published var searchPath: [String] = []
    @Published var searchQuery = ""

    static func link(for appID: String) -> URL {
        URL(string: "\(scheme)://\(appID)")!
    }

    /// いまのタブでアプリを開く（push）。
    func open(_ appID: String) {
        guard MiniAppRegistry.app(appID) != nil else { return }
        switch tab {
        case .apps: appsPath.append(appID)
        case .widgets: widgetsPath.append(appID)
        case .search: searchPath.append(appID)
        }
    }

    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return }
        let target = (url.host(percentEncoded: false) ?? "").lowercased()

        switch target {
        case "", "home", "apps":
            tab = .apps
            appsPath = []
        case "widgets":
            tab = .widgets
            widgetsPath = []
        case "search":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            searchQuery = components?.queryItems?.first { $0.name == "q" }?.value ?? ""
            tab = .search
            searchPath = []
        default:
            guard MiniAppRegistry.app(target) != nil else { return }
            tab = .apps
            appsPath = [target]
        }
    }
}
