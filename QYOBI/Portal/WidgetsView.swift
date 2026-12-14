import SwiftUI

/// 各アプリの要約をカードで並べるタブ。並び順はホームのグリッドと共通。
/// ツールバー（並び替え・選択・設定）はアプリタブと同じものを共通のバーに出す（`PortalToolbar`）。
struct WidgetsView: View {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter
    @ObservedObject var state: PortalSelection
    @State private var dragging: DragToken?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(store.orderedApps) { app in
                    Button { tap(app.id) } label: {
                        WidgetCard(app: app, showsChevron: state.mode == .normal)
                            .overlay(alignment: .topTrailing) {
                                if state.mode == .select {
                                    selectionMark(app.id)
                                        .padding(14)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    // 横に長いカードは少しの角度でも大きく動くので、控えめに揺らす
                    .jiggle(state.mode == .reorder, angle: 0.4)
                    .reorderable(state.mode == .reorder, section: .grid, id: app.id,
                                 items: $store.order, dragging: $dragging)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
        .onChange(of: state.mode) {
            dragging = nil
        }
        .sensoryFeedback(.selection, trigger: state.selection)
    }

    private func tap(_ id: String) {
        switch state.mode {
        case .normal: router.open(id)
        case .select: state.toggle(id)
        case .reorder: break
        }
    }

    private func selectionMark(_ id: String) -> some View {
        let isOn = state.selection.contains(id)
        return Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .symbolRenderingMode(.hierarchical)
    }
}

private struct WidgetCard: View {
    let app: MiniApp
    var showsChevron = true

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
                    .opacity(showsChevron ? 1 : 0)
            }
            MiniAppRegistry.widget(for: app.id)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
