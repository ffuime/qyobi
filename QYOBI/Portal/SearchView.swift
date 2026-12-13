import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter

    private var query: String { router.searchQuery }

    private var results: [MiniApp] {
        let apps = store.orderedApps
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        return apps.filter { app in
            app.name.localizedStandardContains(q) || app.keywords.contains { $0.localizedStandardContains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List(results) { app in
                NavigationLink(value: app.id) {
                    HStack(spacing: 12) {
                        MiniAppIcon(app: app, size: 32)
                        Text(app.name)
                        if store.isFavorite(app.id) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("検索")
            .searchable(text: $router.searchQuery, prompt: "アプリを検索")
            .navigationDestination(for: String.self) { id in
                MiniAppRegistry.destination(for: id)
            }
        }
    }
}
