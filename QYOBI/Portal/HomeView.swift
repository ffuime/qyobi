import SwiftUI

enum HomeMode {
    case normal
    case reorder
    case select
}

/// アプリタブ。ツールバー（並び替え・選択・設定）はトップの共通のバーに出す（`PortalToolbar`）。
struct HomeView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter
    @ObservedObject var state: PortalSelection
    @State private var dragging: DragToken?

    private var mode: HomeMode { state.mode }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)

    var body: some View {
            // グリッドをListの行に入れると長押しで行ごと持ち上がるため、
            // 全体はScrollViewにして、お気に入りだけ高さ固定のListを埋め込む。
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !store.favorites.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionHeader("お気に入り")
                            favoritesList
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeader("すべてのアプリ")
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(store.orderedApps) { app in
                                gridTile(app)
                                    .jiggle(mode == .reorder)
                                    .reorderable(mode == .reorder, section: .grid, id: app.id,
                                                 items: $store.order, dragging: $dragging)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .background(Color(.systemGroupedBackground))
            .onChange(of: state.mode) {
                dragging = nil
            }
            .sensoryFeedback(.selection, trigger: state.selection)
            .sensoryFeedback(.success, trigger: store.favorites.count)
    }

    // MARK: - お気に入り（ネイティブのリスト並び替え）

    private let favoriteRowHeight: CGFloat = 52

    private var favoritesList: some View {
        List {
            ForEach(store.favoriteApps) { app in
                favoriteRow(app)
                    .frame(height: favoriteRowHeight)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(Color(.secondarySystemGroupedBackground))
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowSeparator(app.id == store.favorites.last ? .hidden : .visible, edges: .bottom)
            }
            .onMove { from, to in
                store.favorites.move(fromOffsets: from, toOffset: to)
            }
        }
        .listStyle(.plain)
        .scrollDisabled(true)
        .scrollContentBackground(.hidden)
        .contentMargins(.vertical, 0, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, favoriteRowHeight)
        .environment(\.editMode, .constant(mode == .reorder ? .active : .inactive))
        .frame(height: CGFloat(store.favorites.count) * favoriteRowHeight)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 16)
    }


    private func favoriteRow(_ app: MiniApp) -> some View {
        Button { tap(app.id) } label: {
            HStack(spacing: 12) {
                MiniAppIcon(app: app, size: 32)
                Text(app.name)
                    .foregroundStyle(.primary)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Spacer()
                switch mode {
                case .normal:
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                case .reorder:
                    EmptyView()
                case .select:
                    selectionMark(app.id)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu(mode == .normal ? ContextMenu { appMenuItems(app.id) } : nil)
    }

    // MARK: - すべてのアプリ（グリッド）

    private func gridTile(_ app: MiniApp) -> some View {
        Button { tap(app.id) } label: {
            VStack(spacing: 6) {
                MiniAppIcon(app: app)
                    .overlay(alignment: .topTrailing) {
                        if mode == .select {
                            selectionMark(app.id)
                                .background(Circle().fill(Color(.systemBackground)))
                                .offset(x: 6, y: -6)
                        } else if store.isFavorite(app.id) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.yellow)
                                .padding(3)
                                .background(Circle().fill(Color(.systemBackground)))
                                .offset(x: 6, y: -6)
                        }
                    }
                Text(app.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu(mode == .normal ? ContextMenu { appMenuItems(app.id) } : nil)
    }

    // MARK: - 共通部品

    private func selectionMark(_ id: String) -> some View {
        let isOn = state.selection.contains(id)
        return Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .symbolRenderingMode(.hierarchical)
    }

    @ViewBuilder
    private func appMenuItems(_ id: String) -> some View {
        if store.isFavorite(id) {
            Button("お気に入りから外す", systemImage: "star.slash") { store.toggleFavorite(id) }
        } else {
            Button("お気に入りに追加", systemImage: "star") { store.toggleFavorite(id) }
        }
        Button("リンクをコピー", systemImage: "link") {
            UIPasteboard.general.string = AppRouter.link(for: id).absoluteString
        }
    }

    private func tap(_ id: String) {
        switch mode {
        case .normal:
            router.open(id)
        case .select:
            state.toggle(id)
        case .reorder:
            break
        }
    }
}
