import SwiftUI

enum HomeMode {
    case normal
    case reorder
    case select
}

struct HomeView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter
    @State private var mode: HomeMode = .normal
    @State private var selection: Set<String> = []
    @State private var dragging: DragToken?
    @State private var showSettings = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)

    var body: some View {
        NavigationStack(path: $router.appsPath) {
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
            .navigationBarTitleDisplayMode(.inline)
            .modifier(HomeToolbar(
                mode: $mode,
                hasSelection: !selection.isEmpty,
                onFavorite: applyFavorite,
                onSettings: { showSettings = true }
            ))
            .sheet(isPresented: $showSettings) {
                PortalSettingsView()
            }
            .navigationDestination(for: String.self) { id in
                MiniAppRegistry.destination(for: id)
            }
            .onChange(of: mode) {
                selection = []
                dragging = nil
            }
            .sensoryFeedback(.selection, trigger: selection)
            .sensoryFeedback(.success, trigger: store.favorites.count)
        }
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
        let isOn = selection.contains(id)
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
            router.appsPath.append(id)
        case .select:
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        case .reorder:
            break
        }
    }

    private func applyFavorite(_ isOn: Bool) {
        withAnimation(.snappy) {
            store.setFavorite(selection, isOn: isOn)
            mode = .normal
        }
    }
}

// MARK: - ツールバー

/// 右上の「並び替え／★」「選択」「設定」をまとめたツールバーのグループ。
private struct HomeToolbar: ViewModifier {
    @Binding var mode: HomeMode
    let hasSelection: Bool
    let onFavorite: (Bool) -> Void
    let onSettings: () -> Void

    func body(content: Content) -> some View {
        content.toolbar {
            // iOS 26では1つのグループが1つのガラスにまとまる
            ToolbarItemGroup(placement: .topBarTrailing) { buttons }
        }
    }

    /// 通常: 並び替え・選択・設定 / 並び替え中: 黒背景のチェックのみ / 選択中: ★・選択・★斜線
    /// モードが変わるたびにボタンを作り直し、グループ内のアイコンが消える不具合を避ける。
    @ViewBuilder
    private var buttons: some View {
        switch mode {
        case .select:
            Button("お気に入りに追加", systemImage: "star.fill") { onFavorite(true) }
                .disabled(!hasSelection)
                .id("favorite-on")
            Button("選択を終了", systemImage: "checkmark.app.fill") { setMode(.normal) }
                .id("select-on")
            Button("お気に入りから外す", systemImage: "star.slash.fill") { onFavorite(false) }
                .disabled(!hasSelection)
                .id("favorite-off")
        case .reorder:
            doneButton
                .id("reorder-done")
        case .normal:
            Button("並び替え", systemImage: "line.3.horizontal.decrease") { setMode(.reorder) }
                .id("reorder")
            Button("選択", systemImage: "checkmark.app") { setMode(.select) }
                .id("select-off")
            Button("設定", systemImage: "gearshape", action: onSettings)
                .id("settings")
        }
    }

    /// 並び替えを終える黒背景のボタン。
    @ViewBuilder
    private var doneButton: some View {
        let button = Button("並び替えを終了", systemImage: "checkmark") { setMode(.normal) }
            .tint(.black)
            .foregroundStyle(.white)
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
        }
    }

    private func setMode(_ newMode: HomeMode) {
        withAnimation(.snappy) { mode = newMode }
    }
}
