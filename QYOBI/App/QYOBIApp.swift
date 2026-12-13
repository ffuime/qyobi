import SwiftUI

@main
struct QYOBIApp: App {
    @StateObject private var store = PortalStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}

enum RootTab: Hashable {
    case apps
    case search
}

struct RootView: View {
    @State private var tab: RootTab = .apps

    var body: some View {
        TabView(selection: $tab) {
            Tab("アプリ", systemImage: "circle.grid.cross.fill", value: RootTab.apps) {
                HomeView()
            }
            Tab("検索", systemImage: "magnifyingglass", value: RootTab.search, role: .search) {
                SearchView()
            }
        }
        .tint(.primary)
    }
}
