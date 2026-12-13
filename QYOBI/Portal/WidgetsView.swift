import SwiftUI

/// 各アプリの要約をカードで並べるタブ。並び順はホームのグリッドに合わせる。
struct WidgetsView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        NavigationStack(path: $router.widgetsPath) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.orderedApps) { app in
                        Button { router.widgetsPath.append(app.id) } label: {
                            WidgetCard(app: app)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ウィジェット")
            .navigationDestination(for: String.self) { id in
                MiniAppRegistry.destination(for: id)
            }
        }
    }
}

private struct WidgetCard: View {
    let app: MiniApp

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                MiniAppIcon(app: app, size: 22)
                Text(app.name)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            MiniAppRegistry.widget(for: app.id)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
