import SwiftUI
import UIKit

@main
struct QYOBIApp: App {
    @StateObject private var store = PortalStore()
    @StateObject private var router = AppRouter()
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .system

    init() {
        // タブバーの、選んでいないタブは灰色
        // （iOS 26は unselectedItemTintColor を見ないので、アピアランスの「選んでいない」色でも指定する）
        UITabBar.appearance().unselectedItemTintColor = .systemGray
        let item = UITabBarItemAppearance()
        item.normal.iconColor = .systemGray
        item.normal.titleTextAttributes = [.foregroundColor: UIColor.systemGray]
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.stackedLayoutAppearance = item
        appearance.inlineLayoutAppearance = item
        appearance.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            // いちばん外側はUIKitのナビゲーション。アプリはタブバーごと覆うように開く（RootNavigator.swift）
            RootNavigator()
                .ignoresSafeArea()
                .environmentObject(store)
                .environmentObject(router)
                .onOpenURL { router.handle($0) }
                .onAppear { theme.apply(animated: false) }
                .onChange(of: theme) { theme.apply(animated: true) }
        }
    }
}

/// トップ（タブとタブバー）。アプリはこの上に重なる。タブバーは隠さない。
/// タイトル・ツールバーは、共通のナビゲーションバー（RootNavigator）にタブに合わせて出す。
/// 検索タブだけは自分のNavigationStackで検索欄を出し、そのあいだ共通のバーは隠す。
struct RootView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter
    @StateObject private var apps = PortalSelection()
    @StateObject private var widgets = PortalSelection()
    @State private var showSettings = false

    private var current: PortalSelection {
        router.tab == .widgets ? widgets : apps
    }

    private var title: String {
        switch router.tab {
        case .apps: return ""
        case .widgets: return "ウィジェット"
        case .search: return ""
        }
    }

    var body: some View {
        TabView(selection: $router.tab) {
            Tab("アプリ", systemImage: "circle.grid.cross.fill", value: RootTab.apps) {
                HomeView(state: apps)
            }
            Tab("ウィジェット", systemImage: "square.text.square.fill", value: RootTab.widgets) {
                WidgetsView(state: widgets)
            }
            Tab("検索", systemImage: "magnifyingglass", value: RootTab.search, role: .search) {
                SearchView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(PortalToolbar(
            state: current,
            visible: router.tab != .search,
            onFavorite: applyFavorite,
            onSettings: { showSettings = true }
        ))
        .sheet(isPresented: $showSettings) {
            PortalSettingsView()
        }
        .onChange(of: router.tab) {
            apps.mode = .normal
            widgets.mode = .normal
        }
    }

    private func applyFavorite(_ isOn: Bool) {
        let state = current
        withAnimation(.snappy) {
            store.setFavorite(state.selection, isOn: isOn)
            state.mode = .normal
        }
    }
}
