import SwiftUI

enum HomeMode {
    case normal
    case reorder
    case select
}

struct HomeView: View {
    @EnvironmentObject private var store: PortalStore
    @State private var mode: HomeMode = .normal
    @State private var selection: Set<String> = []
    @State private var dragging: DragToken?
    @State private var path: [String] = []

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if !store.favorites.isEmpty {
                        favoritesSection
                    }
                    gridSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("QYOBI")
            .modifier(HomeToolbar(mode: $mode, hasSelection: !selection.isEmpty, onFavorite: applyFavorite))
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

    // MARK: - お気に入り（縦リスト）

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("お気に入り")
            VStack(spacing: 0) {
                ForEach(store.favorites, id: \.self) { id in
                    if let app = MiniAppRegistry.app(id) {
                        favoriteRow(app)
                            .reorderable(mode == .reorder, section: .favorites, id: id,
                                         items: $store.favorites, dragging: $dragging)
                        if id != store.favorites.last {
                            Divider().padding(.leading, 62)
                        }
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func favoriteRow(_ app: MiniApp) -> some View {
        Button { tap(app.id) } label: {
            HStack(spacing: 12) {
                MiniAppIcon(app: app, size: 36)
                Text(app.name)
                    .foregroundStyle(.primary)
                Spacer()
                switch mode {
                case .normal:
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                case .reorder:
                    Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                case .select:
                    selectionMark(app.id)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu(mode == .normal ? ContextMenu { favoriteMenuItem(app.id) } : nil)
    }

    // MARK: - すべてのアプリ（グリッド）

    private var gridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("すべてのアプリ")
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
        .contextMenu(mode == .normal ? ContextMenu { favoriteMenuItem(app.id) } : nil)
    }

    // MARK: - 共通部品

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    private func selectionMark(_ id: String) -> some View {
        let isOn = selection.contains(id)
        return Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .symbolRenderingMode(.hierarchical)
    }

    @ViewBuilder
    private func favoriteMenuItem(_ id: String) -> some View {
        if store.isFavorite(id) {
            Button("お気に入りから外す", systemImage: "star.slash") { store.toggleFavorite(id) }
        } else {
            Button("お気に入りに追加", systemImage: "star") { store.toggleFavorite(id) }
        }
    }

    private func tap(_ id: String) {
        switch mode {
        case .normal:
            path.append(id)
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

/// 右上のピル。iOS 26では「並び替え／★」と「選択」を別のピルに分ける。
private struct HomeToolbar: ViewModifier {
    @Binding var mode: HomeMode
    let hasSelection: Bool
    let onFavorite: (Bool) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) { actionButtons }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) { selectButton }
            }
        } else {
            content.toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    actionButtons
                    selectButton
                }
            }
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch mode {
        case .select:
            Button("お気に入りに追加", systemImage: "star.fill") { onFavorite(true) }
                .disabled(!hasSelection)
            Button("お気に入りから外す", systemImage: "star.slash.fill") { onFavorite(false) }
                .disabled(!hasSelection)
        case .reorder:
            Button("完了") { withAnimation { mode = .normal } }
                .fontWeight(.semibold)
        case .normal:
            Button("並び替え", systemImage: "line.3.horizontal.decrease") {
                withAnimation { mode = .reorder }
            }
        }
    }

    private var selectButton: some View {
        Button("選択", systemImage: mode == .select ? "checkmark.app.fill" : "checkmark.app") {
            withAnimation { mode = mode == .select ? .normal : .select }
        }
    }
}
