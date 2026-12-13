import SwiftUI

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

/// タブ画面の上に、開いたアプリを「次の画面に進む」ように重ねる。
/// アプリは右から入ってきてタブバーごと覆い、タブ画面は少し左に下がって暗くなる。
struct RootView: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        let isAppOpen = router.openApp != nil

        ZStack {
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
            .visualEffect { content, proxy in
                content.offset(x: isAppOpen ? -proxy.size.width * 0.3 : 0)
            }
            .overlay {
                Color.black
                    .opacity(isAppOpen ? 0.15 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .allowsHitTesting(!isAppOpen)
            .accessibilityHidden(isAppOpen)

            if let appID = router.openApp {
                MiniAppRegistry.destination(for: appID)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        Rectangle()
                            .fill(Color(.systemBackground))
                            .shadow(color: .black.opacity(0.18), radius: 16)
                            .ignoresSafeArea()
                    }
                    .environment(\.closeMiniApp, CloseMiniAppAction { router.close() })
                    .id(appID)
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
                    .accessibilityAddTraits(.isModal)
            }
        }
    }
}
