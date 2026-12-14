import SwiftUI

/// 検索タブ。検索欄はタブバーと結びつくので、このタブだけ自分のNavigationStackを持つ
/// （そのあいだ共通のバーは RootNavigator が隠す）。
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
                Button { router.open(app.id) } label: {
                    HStack(spacing: 12) {
                        MiniAppIcon(app: app, size: 32)
                        Text(app.name)
                            .foregroundStyle(.primary)
                        if store.isFavorite(app.id) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
            }
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("検索")
            .searchable(text: $router.searchQuery, prompt: "アプリを検索")
        }
    }
}
