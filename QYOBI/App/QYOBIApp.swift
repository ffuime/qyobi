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
    /// アプリを標準のpush遷移で開く。アプリの中ではタブバーを出さない。
    func miniAppDestinations() -> some View {
        navigationDestination(for: String.self) { id in
            MiniAppRegistry.destination(for: id)
                .toolbar(.hidden, for: .tabBar)
        }
    }
}
