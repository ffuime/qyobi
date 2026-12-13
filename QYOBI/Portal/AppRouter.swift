import SwiftUI

enum RootTab: Hashable {
    case apps
    case widgets
    case search
}

/// 開いているアプリを閉じてQYOBIに戻る操作。各アプリは `@Environment(\.closeMiniApp)` で受け取る。
struct CloseMiniAppAction {
    let action: () -> Void
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry var closeMiniApp = CloseMiniAppAction {}
}

/// タブと、いま開いているアプリの状態。ディープリンクもここで受ける。
///
/// - qyobi://            … アプリタブのトップ
/// - qyobi://<アプリid>  … そのアプリを開く（例: qyobi://flicul）
/// - qyobi://widgets     … ウィジェットタブ
/// - qyobi://search?q=語 … 検索タブを語句入りで開く
final class AppRouter: ObservableObject {
    static let scheme = "qyobi"

    @Published var tab: RootTab = .apps
    /// 開いているアプリ。タブバーごと覆って次の画面に進むように表示する。
    @Published private(set) var openApp: String?
    @Published var searchQuery = ""

    static let pushAnimation = Animation.smooth(duration: 0.42)

    static func link(for appID: String) -> URL {
        URL(string: "\(scheme)://\(appID)")!
    }

    func open(_ appID: String) {
        guard MiniAppRegistry.app(appID) != nil else { return }
        withAnimation(Self.pushAnimation) { openApp = appID }
    }

    func close() {
        withAnimation(Self.pushAnimation) { openApp = nil }
    }

    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return }
        let target = (url.host(percentEncoded: false) ?? "").lowercased()

        switch target {
        case "", "home", "apps":
            close()
            tab = .apps
        case "widgets":
            close()
            tab = .widgets
        case "search":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            searchQuery = components?.queryItems?.first { $0.name == "q" }?.value ?? ""
            close()
            tab = .search
        default:
            open(target)
        }
    }
}
