import SwiftUI

@main
struct QYOBIApp: App {
    @UIApplicationDelegateAdaptor(QYOBIAppDelegate.self) private var appDelegate
    @StateObject private var store = PortalStore()
    @StateObject private var router = AppRouter()
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .system

    var body: some Scene {
        WindowGroup {
            // ホームが一番下。アプリは標準のNavigationStackのpush遷移で開く（戻るボタン・左端スワイプも標準）。
            // アプリの中の画面も同じNavigationStackに `navigationDestination` で積む。
            NavigationStack(path: $router.path) {
                HomeView()
                    .navigationDestination(for: String.self) { id in
                        MiniAppRegistry.destination(for: id)
                    }
            }
            .tint(.primary)
            .environmentObject(store)
            .environmentObject(router)
            .onOpenURL { router.handle($0) }
            .onAppear { theme.apply(animated: false) }
            .onChange(of: theme) { theme.apply(animated: true) }
        }
    }
}
