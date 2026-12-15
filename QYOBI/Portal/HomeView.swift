import SwiftUI

enum HomeMode {
    case normal
    case reorder
    case select
}

/// ホーム。お気に入りとアプリのグリッド。検索欄に入力すると、アプリの一覧が絞り込まれる。
/// ツールバー（並び替え・選択・設定）は `PortalToolbar`。アプリはNavigationStackでpushして開く。
struct HomeView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter
    @StateObject private var state = PortalSelection()
    @State private var dragging: DragToken?
    @State private var showSettings = false

    @AppStorage(PortalPrefs.columns) private var columnCount = PortalPrefs.defaultColumns
    @AppStorage(PortalPrefs.showNames) private var showNames = true

    private var mode: HomeMode { state.mode }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: min(max(columnCount, 3), 5))
    }

    /// 列が少ないほどアイコンを大きく
    private var iconSize: CGFloat {
        switch columnCount {
        case ...3: 72
        case 4: 60
        default: 52
        }
    }

    private var query: String { router.searchQuery.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Group {
            if query.isEmpty {
                home
            } else {
                searchResults
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $router.searchQuery, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "アプリを検索")
        .modifier(PortalToolbar(
            state: state,
            onFavorite: applyFavorite,
            onSettings: { showSettings = true }
        ))
        .sheet(isPresented: $showSettings) {
            PortalSettingsView()
        }
        .onChange(of: state.mode) {
            dragging = nil
        }
        .qyobiHaptic(.selection, trigger: state.selection)
        .qyobiHaptic(.success, trigger: store.favorites.count)
    }

    private func applyFavorite(_ isOn: Bool) {
        withAnimation(.snappy) {
            store.setFavorite(state.selection, isOn: isOn)
            state.mode = .normal
        }
    }

    // MARK: - ホーム

    private var home: some View {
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
                        ForEach(store.visibleApps) { app in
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
    }

    // MARK: - 検索結果

    private var results: [MiniApp] {
        store.visibleApps.filter { app in
            app.name.localizedStandardContains(query) || app.keywords.contains { $0.localizedStandardContains(query) }
        }
    }

    private var searchResults: some View {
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

    /// 長押しのメニューはアイコンだけに付ける（名前や行の余白では出さない）。タップは行全体で開く。
    private func favoriteRow(_ app: MiniApp) -> some View {
        HStack(spacing: 12) {
            menuTarget(for: app, size: 32)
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
        .onTapGesture { tap(app.id) }
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - すべてのアプリ（グリッド）

    private func gridTile(_ app: MiniApp) -> some View {
        VStack(spacing: 6) {
            menuTarget(for: app, size: iconSize)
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
            if showNames {
                Text(app.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { tap(app.id) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - 共通部品

    /// アイコン。長押しのメニューと、そのプレビューの形はアイコンだけ。
    private func menuTarget(for app: MiniApp, size: CGFloat) -> some View {
        MiniAppIcon(app: app, size: size)
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .contextMenu(mode == .normal ? ContextMenu { appMenuItems(app.id) } : nil)
    }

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
