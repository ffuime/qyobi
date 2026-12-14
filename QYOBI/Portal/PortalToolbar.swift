import SwiftUI

// MARK: - ツールバー

/// アプリタブ・ウィジェットタブの「並び替え」「選択」のモードと、選んでいるアプリ。タブごとに1つ持つ。
final class PortalSelection: ObservableObject {
    @Published var mode: HomeMode = .normal {
        didSet { if mode != oldValue { selection = [] } }
    }
    @Published var selection: Set<String> = []

    func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
}

/// 右上の「並び替え／★」「選択」「設定」をまとめたツールバーのグループ。
/// アプリタブとウィジェットタブで共通。トップの共通のナビゲーションバーに出す。
struct PortalToolbar: ViewModifier {
    @ObservedObject var state: PortalSelection
    /// 検索タブではボタンを出さない
    let visible: Bool
    let onFavorite: (Bool) -> Void
    let onSettings: () -> Void

    private var mode: HomeMode { state.mode }
    private var hasSelection: Bool { !state.selection.isEmpty }

    func body(content: Content) -> some View {
        content.toolbar {
            // iOS 26では1つのグループが1つのガラスにまとまる
            ToolbarItemGroup(placement: .topBarTrailing) {
                if visible { buttons }
            }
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
            // ライトは黒、ダークは白の背景
            .tint(.primary)
            .foregroundStyle(Color(.systemBackground))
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
        withAnimation(.snappy) { state.mode = newMode }
    }
}
