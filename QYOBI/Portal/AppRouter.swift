import SwiftUI

enum RootTab: Hashable {
    case apps
    case widgets
    case search
}

/// タブと、開いているアプリの状態。ディープリンクもここで受ける。
///
/// - qyobi://            … アプリタブのトップ
/// - qyobi://<アプリid>  … そのアプリを開く（例: qyobi://flicul）
/// - qyobi://widgets     … ウィジェットタブ
/// - qyobi://search?q=語 … 検索タブを語句入りで開く
final class AppRouter: ObservableObject {
    static let scheme = "qyobi"

    @Published var tab: RootTab = .apps
    /// 開いているアプリ。タブの上に標準のpush遷移で重なる（RootNavigator と同期）。
    @Published var path: [String] = []
    @Published var searchQuery = ""

    static func link(for appID: String) -> URL {
        URL(string: "\(scheme)://\(appID)")!
    }

    /// アプリを開く（push）。戻ると開いたときのタブに戻る。
    func open(_ appID: String) {
        guard MiniAppRegistry.app(appID) != nil else { return }
        path.append(appID)
    }

    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return }
        let target = (url.host(percentEncoded: false) ?? "").lowercased()

        switch target {
        case "", "home", "apps":
            tab = .apps
            path = []
        case "widgets":
            tab = .widgets
            path = []
        case "search":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            searchQuery = components?.queryItems?.first { $0.name == "q" }?.value ?? ""
            tab = .search
            path = []
        default:
            guard MiniAppRegistry.app(target) != nil else { return }
            tab = .apps
            path = [target]
        }
    }
}
