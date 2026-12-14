import SwiftUI
import UIKit

@main
struct QYOBIApp: App {
    @StateObject private var store = PortalStore()
    @StateObject private var router = AppRouter()
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .system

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

/// トップ（タブとタブバー）。アプリはこの上に重なる。
/// 各タブは自分のNavigationStackでタイトル・ツールバー・検索を出す。タブバーは隠さない。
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
