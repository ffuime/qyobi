import SwiftUI
import UIKit

@main
struct QYOBIApp: App {
    @StateObject private var store = PortalStore()
    @StateObject private var router = AppRouter()
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .system

    init() {
        UINavigationController.installTabBarHiding()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(router)
                .onOpenURL { router.handle($0) }
                .onAppear { theme.apply(animated: false) }
                .onChange(of: theme) { theme.apply(animated: true) }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            Tab("アプリ", systemImage: "circle.grid.cross.fill", value: RootTab.apps) {
                HomeView()
            }
            Tab("ウィジェット", systemImage: "square.text.square.fill", value: RootTab.widgets) {
                WidgetsView()
            }
            Tab("検索", systemImage: "magnifyingglass", value: RootTab.search, role: .search) {
                SearchView()
            }
        }
        .tint(.primary)
    }
}

extension View {
    /// アプリを標準のpush遷移で開く。アプリの中ではタブバーを出さない
    /// （`hidesBottomBarWhenPushed` で、タブバーは前の画面と一緒にスライドする）。
    func miniAppDestinations() -> some View {
        navigationDestination(for: String.self) { id in
            MiniAppRegistry.destination(for: id)
                // 戻るボタンは出さない。戻るのは左端からのスワイプ
                .navigationBarBackButtonHidden(true)
        }
    }
}

/// 戻るボタンを隠すと左端スワイプの「戻る」も止まるので、前の画面があるときは効くようにする。
extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }

    /// 2画面目以降はタブバーを隠す。UIKit標準の隠し方なので、push／戻るスワイプのあいだ
    /// タブバーは最初の画面に付いたまま一緒に動き、途中で消えない。
    static func installTabBarHiding() {
        guard !tabBarHidingInstalled else { return }
        tabBarHidingInstalled = true
        swap(#selector(pushViewController(_:animated:)), #selector(qyobi_pushViewController(_:animated:)))
        swap(#selector(setViewControllers(_:animated:)), #selector(qyobi_setViewControllers(_:animated:)))
    }

    private static var tabBarHidingInstalled = false

    private static func swap(_ original: Selector, _ replacement: Selector) {
        guard let a = class_getInstanceMethod(UINavigationController.self, original),
              let b = class_getInstanceMethod(UINavigationController.self, replacement) else { return }
        method_exchangeImplementations(a, b)
    }

    @objc private func qyobi_pushViewController(_ viewController: UIViewController, animated: Bool) {
        if !viewControllers.isEmpty { viewController.hidesBottomBarWhenPushed = true }
        qyobi_pushViewController(viewController, animated: animated)
    }

    @objc private func qyobi_setViewControllers(_ controllers: [UIViewController], animated: Bool) {
        for (index, controller) in controllers.enumerated() where index > 0 {
            controller.hidesBottomBarWhenPushed = true
        }
        qyobi_setViewControllers(controllers, animated: animated)
    }
}
