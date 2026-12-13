import SwiftUI
import UIKit

/// フリック電卓 Flicul。
struct FliculView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = FliculModel()

    /// サイドバーの開き具合（0 = 閉じている, 1 = 開いている）
    @State private var sidebarProgress: CGFloat = 0
    @State private var dragStartProgress: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let sidebarWidth = min(geo.size.width * 0.8, 340)
            let p = sidebarProgress

            ZStack(alignment: .topLeading) {
                FliculSidebar(model: model, insets: insets) { entry in
                    model.restore(entry)
                    setSidebar(open: false)
                }
                .frame(width: sidebarWidth)
                .frame(maxHeight: .infinity)
                .offset(x: -40 * (1 - p))
                .opacity(0.3 + 0.7 * p)
                .simultaneousGesture(sidebarDrag(width: sidebarWidth))

                // 前の画面へ戻る途中で止めたように、電卓の画面ごと右へずらす
                calculator(insets: insets)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))
                    .overlay(Color.black.opacity(0.3 * p).allowsHitTesting(false))
                    .clipShape(RoundedRectangle(cornerRadius: 44 * min(p * 4, 1), style: .continuous))
                    .shadow(color: .black.opacity(0.3 * p), radius: 24)
                    .overlay(alignment: .leading) { sidebarHandle(width: sidebarWidth) }
                    .offset(x: sidebarWidth * p)
            }
            .background(Color(.secondarySystemBackground))
            .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar, .tabBar)
        .navigationBarBackButtonHidden(true)
    }

    // MARK: - 電卓

    private func calculator(insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            HStack {
                FliculCircleButton(title: "履歴", symbol: "clock.arrow.circlepath") {
                    setSidebar(open: true)
                }
                Spacer()
                FliculCircleButton(title: "閉じる", symbol: "xmark") {
                    dismiss()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, insets.top + 8)

            Spacer(minLength: 16)

            display
                .padding(.horizontal, 24)

            keypad
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .padding(.bottom, insets.bottom + 16)
        }
        // キー以外のどこでも、左にスワイプすると1文字消す（キーは自分のフリックが優先される）
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    let t = value.translation
                    guard t.width < -40, abs(t.width) > abs(t.height) else { return }
                    model.backspace()
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                }
        )
    }

    /// キーボードのすぐ上：薄く小さい計算式と、太く大きい結果。すべて右寄せ。
    /// 長押しでクリア（計算は履歴に残る）。
    private var display: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(model.expression.isEmpty ? " " : model.expression)
                .font(.system(size: 22, weight: .regular, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
            Text(model.resultText)
                .font(.system(size: 80, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .contentTransition(.numericText())
                .animation(.snappy, value: model.resultText)
        }
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .bottomTrailing)
        .multilineTextAlignment(.trailing)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.5) {
            withAnimation(.snappy) { model.clear() }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "クリア") { model.clear() }
        .accessibilityAction(named: "1文字消す") { model.backspace() }
    }

    /// 上から 123 / 456 / 789 / 0(2つ分) .　ボタンは正方形で、左右に余白ができる。
    /// 5：左 + ・上 × ・右 ÷ ・下 −　8：左 ( ・右 )
    private var keypad: some View {
        Grid(horizontalSpacing: FlickKey.spacing, verticalSpacing: FlickKey.spacing) {
            GridRow {
                key("1"); key("2"); key("3")
            }
            GridRow {
                key("4")
                key("5", flicks: [.left: "+", .up: "×", .right: "÷", .down: "−"])
                key("6")
            }
            GridRow {
                key("7")
                key("8", flicks: [.left: "(", .right: ")"])
                key("9")
            }
            GridRow {
                key("0", columns: 2).gridCellColumns(2)
                key(".")
            }
        }
    }

    private func key(_ label: String, flicks: [FlickDirection: String] = [:], columns: Int = 1) -> some View {
        FlickKey(label: label, flicks: flicks, columns: columns) { model.input($0) }
    }

    // MARK: - サイドバー

    /// 閉じているときは左端の細い帯（端からのスワイプ用）、開いているときは電卓全体を覆って閉じる操作を受ける。
    @ViewBuilder
    private func sidebarHandle(width: CGFloat) -> some View {
        if sidebarProgress > 0 {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { setSidebar(open: false) }
                .gesture(sidebarDrag(width: width))
        } else {
            Color.clear
                .frame(width: 16)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(sidebarDrag(width: width))
        }
    }

    private func sidebarDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if dragStartProgress == nil {
                    // 縦スクロールは無視する
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragStartProgress = sidebarProgress
                }
                guard let start = dragStartProgress else { return }
                sidebarProgress = min(max(start + value.translation.width / width, 0), 1)
            }
            .onEnded { value in
                guard let start = dragStartProgress else { return }
                dragStartProgress = nil
                let predicted = start + value.predictedEndTranslation.width / width
                setSidebar(open: predicted > 0.5)
            }
    }

    private func setSidebar(open: Bool) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            sidebarProgress = open ? 1 : 0
        }
    }
}

// MARK: - 履歴サイドバー

private struct FliculSidebar: View {
    @ObservedObject var model: FliculModel
    let insets: EdgeInsets
    let onSelect: (FliculHistoryEntry) -> Void
    @State private var confirmClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("履歴")
                    .font(.largeTitle.weight(.bold))
                Spacer()
                if !model.history.isEmpty {
                    Button("履歴を消去", systemImage: "trash") { confirmClear = true }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, insets.top + 12)
            .padding(.bottom, 12)

            if model.history.isEmpty {
                ContentUnavailableView(
                    "履歴はまだありません",
                    systemImage: "clock",
                    description: Text("結果を長押ししてクリアすると、その計算がここに残ります。")
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.history) { entry in
                            Button { onSelect(entry) } label: {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(entry.expression)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                    Text(entry.result)
                                        .font(.title2.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.5)
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, insets.bottom + 12)
                }
            }
        }
        .confirmationDialog("履歴をすべて消去しますか？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("消去", role: .destructive) { model.clearHistory() }
        }
    }
}

// MARK: - 部品

private struct FliculCircleButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 30, height: 30)
        }
        .buttonBorderShape(.circle)
        .tint(.primary)
        .accessibilityLabel(title)

        if #available(iOS 26, *) {
            button.buttonStyle(.glass)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

// MARK: - ウィジェット

/// ウィジェットタブ用：最近の計算を3件表示する。
struct FliculWidget: View {
    @AppStorage(FliculStorage.historyKey) private var historyData = Data()

    var body: some View {
        let entries = Array(FliculStorage.decodeHistory(historyData).prefix(3))
        if entries.isEmpty {
            Text("まだ計算していません")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                ForEach(entries) { entry in
                    HStack {
                        Text(entry.expression)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                        Spacer()
                        Text(entry.result)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}
