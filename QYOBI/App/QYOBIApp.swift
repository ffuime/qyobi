import SwiftUI
import UIKit

@main
struct QYOBIApp: App {
    @StateObject private var store = PortalStore()
    @StateObject private var router = AppRouter()
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .system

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
    /// アプリを標準のpush遷移で開く。タブバーは一番上の画面だけに出す。
    /// 遷移のあいだはタブバーの写しが画面と一緒にスライドする（`TabBarTransition`）。
    func miniAppDestinations() -> some View {
        background(TabBarSnapshotSource().frame(width: 0, height: 0))
        .navigationDestination(for: String.self) { id in
            MiniAppRegistry.destination(for: id)
                .background(TabBarSlide().frame(width: 0, height: 0))
                .toolbar(.hidden, for: .tabBar)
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
}
