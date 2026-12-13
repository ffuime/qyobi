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
            List {
                // 大きいタイトルの位置にロゴを置く（スクロールすると一緒に流れる）
                Section {
                    HStack {
                        Wordmark(height: 30)
                        Spacer()
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                    .moveDisabled(true)
                    .accessibilityAddTraits(.isHeader)
                }
                if !store.favorites.isEmpty {
                    Section("お気に入り") {
                        ForEach(store.favoriteApps) { app in
                            favoriteRow(app)
                        }
                        .onMove { from, to in
                            store.favorites.move(fromOffsets: from, toOffset: to)
                        }
                    }
                }
                Section("すべてのアプリ") {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(store.orderedApps) { app in
                            gridTile(app)
                                .jiggle(mode == .reorder)
                                .reorderable(mode == .reorder, section: .grid, id: app.id,
                                             items: $store.order, dragging: $dragging)
                        }
                    }
                    .padding(.vertical, 8)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .listRowBackground(Color.clear)
                    .moveDisabled(true)
                }
            }
            .environment(\.editMode, .constant(mode == .reorder ? .active : .inactive))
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

    private func favoriteRow(_ app: MiniApp) -> some View {
        Button { tap(app.id) } label: {
            HStack(spacing: 12) {
                MiniAppIcon(app: app, size: 32)
                Text(app.name)
                    .foregroundStyle(.primary)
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

/// 左上にロゴ、右上に「並び替え／★」「選択」「設定」のピル。
private struct HomeToolbar: ViewModifier {
    @Binding var mode: HomeMode
    let hasSelection: Bool
    let onFavorite: (Bool) -> Void
    let onSettings: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItem(placement: .topBarTrailing) { pill }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .topBarTrailing) { pill }
            }
        }
    }

    /// ボタンをすべて1つのカプセルにまとめる。
    /// 通常: 並び替え・選択・設定 / 並び替え中: 完了・選択・設定 / 選択中: ★・★斜線・選択
    private var pill: some View {
        Pill {
            switch mode {
            case .select:
                PillButton(title: "お気に入りに追加", symbol: "star.fill", isEnabled: hasSelection) {
                    onFavorite(true)
                }
                PillButton(title: "お気に入りから外す", symbol: "star.slash.fill", isEnabled: hasSelection) {
                    onFavorite(false)
                }
            case .reorder:
                PillTextButton(title: "完了") { setMode(.normal) }
            case .normal:
                PillButton(title: "並び替え", symbol: "line.3.horizontal.decrease") { setMode(.reorder) }
            }
            PillButton(title: "選択", symbol: mode == .select ? "checkmark.app.fill" : "checkmark.app") {
                setMode(mode == .select ? .normal : .select)
            }
            if mode != .select {
                PillButton(title: "設定", symbol: "gearshape", action: onSettings)
            }
        }
    }

    private func setMode(_ newMode: HomeMode) {
        withAnimation(.snappy) { mode = newMode }
    }
}
