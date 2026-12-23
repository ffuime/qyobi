import SwiftUI

/// Sution：シンプルなサブスク管理。1画面に、その月の合計・めくれるカレンダー・支払いの一覧を並べる。
/// 右上は月ごとの支払いの記録（App Storeの購入履歴のような画面）、右下の赤いボタンで追加。
struct SutionView: View {
    @ObservedObject private var store = SutionStore.shared
    @AppStorage("sution.sort") private var sort = SutionSort.date
    /// 今月から何ヶ月ずれているか
    @State private var page = 0
    /// カレンダーでタップした日（その日の支払いだけを出す）
    @State private var selected: Date?
    @State private var editing: SutionEditTarget?
    @State private var pendingDelete: SutionSubscription?
    @State private var showHistory: Bool?

    var body: some View {
        let month = SutionDate.month(page)
        let today = Calendar.current.startOfDay(for: Date())
        let payments = store.payments(inMonthOf: month)
        // 今月は、まだ支払っていないぶんだけ
        let due = page == 0 ? payments.filter { $0.date >= today } : payments
        VStack(spacing: 0) {
            summary(due, month: month)
            SutionCalendarCard(page: $page, selected: $selected)
                .padding(.horizontal, 16)
            listHeader
            list(payments: payments, due: due)
        }
        .background(Color(.systemBackground))
        .overlay(alignment: .bottomTrailing) { fab }
        .tint(.primary)
        .navigationTitle("サブスク")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("記録", systemImage: "backward.fill") { showHistory = true }
                    .tint(.primary)
            }
        }
        .sheet(item: $editing) { target in
            SutionEditor(target: target)
        }
        .navigationDestination(item: $showHistory) { _ in
            SutionHistoryView()
        }
        .alert(
            "「\(pendingDelete?.name ?? "")」を削除しますか？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
        ) {
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
            Button("削除", role: .destructive) {
                if let sub = pendingDelete { withAnimation {
                    store.delete(sub.id)
                    selected = nil
                } }
                pendingDelete = nil
            }
        }
    }

    // MARK: 合計

    private func summary(_ payments: [SutionPayment], month: Date) -> some View {
        let total = payments.reduce(0) { $0 + $1.subscription.price }
        let number = Calendar.current.component(.month, from: month)
        return VStack(spacing: 2) {
            Text(SutionMoney.yen(total))
                .font(.system(size: 44, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(total)))
                .animation(.snappy(duration: 0.5), value: total)
            Text(page == 0 ? "今月の残り" : "\(number)月の支払い")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        // カレンダーのリングのぶんを空ける
        .padding(.bottom, 30)
        .accessibilityElement(children: .combine)
    }

    // MARK: 一覧

    private var listTitle: String {
        if let selected { return SutionDate.monthDay(selected) }
        if sort == .all { return "すべてのサブスク" }
        return page < 0 ? "支払い済み" : "今後の支払い"
    }

    private var listHeader: some View {
        HStack(spacing: 8) {
            Text(listTitle)
                .font(.title3.weight(.bold))
                .contentTransition(.opacity)
            Spacer()
            if selected != nil {
                Button {
                    withAnimation(.snappy) { selected = nil }
                } label: {
                    chip("選択を解除", symbol: "xmark")
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    Picker("並べ替え", selection: $sort) {
                        Section {
                            ForEach([SutionSort.date, .price, .name]) { Text($0.label).tag($0) }
                        }
                        Section {
                            Text(SutionSort.all.label).tag(SutionSort.all)
                        }
                    }
                } label: {
                    chip(sort == .all ? "すべて" : sort.label, symbol: "chevron.down")
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 32)
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 4)
    }

    private func chip(_ text: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Text(text)
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemFill), in: Capsule())
        .contentShape(Capsule())
    }

    @ViewBuilder
    private func list(payments: [SutionPayment], due: [SutionPayment]) -> some View {
        if store.subscriptions.isEmpty {
            message("右下のボタンでサブスクを追加できます")
        } else if let selected {
            rows(payments.filter { Calendar.current.isDate($0.date, inSameDayAs: selected) })
        } else if sort == .all {
            allRows
        } else if due.isEmpty {
            message(page == 0 ? "今月の残りの支払いはありません" : "この月の支払いはありません")
        } else {
            rows(sort.sorted(due))
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, 28)
    }

    private func rows(_ payments: [SutionPayment]) -> some View {
        styled(List {
            ForEach(payments) { payment in
                row(payment.subscription) { SutionPaymentRow(payment: payment) }
            }
        })
    }

    /// 支払いのない月のものも含めて全部。上に年間の合計
    private var allRows: some View {
        let yearly = Int(store.subscriptions.reduce(0.0) { $0 + Double($1.price) * $1.cycle.perYear }.rounded())
        let all = store.subscriptions.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return styled(List {
            HStack {
                Text("年間の合計")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(SutionMoney.yen(yearly) + "/年")
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
            .font(.subheadline)
            .modifier(SutionFadingRow())
            ForEach(all) { sub in
                row(sub) { SutionRow(subscription: sub) }
            }
        })
    }

    /// タップで編集、左スワイプで削除
    private func row<Label: View>(_ sub: SutionSubscription, @ViewBuilder label: () -> Label) -> some View {
        Button { editing = .edit(sub.id) } label: { label() }
            .foregroundStyle(.primary)
            .modifier(SutionFadingRow())
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button { pendingDelete = sub } label: {
                    SwiftUI.Label("削除", systemImage: "minus.circle.fill")
                }
                .tint(.sutionRed)
            }
    }

    private func styled(_ list: some View) -> some View {
        list
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 12, for: .scrollContent)
            .contentMargins(.bottom, 100, for: .scrollContent)
            // 上の端は、見出しの下へとけるように消える
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 16)
                    Color.black
                }
                .ignoresSafeArea()
            }
    }

    private var fab: some View {
        Button { editing = .new } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
                .modifier(SutionFABBackground())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .accessibilityLabel("サブスクを追加")
    }
}

/// 一覧の並べ方。`all` は支払い日に関係なく、登録したもの全部。
enum SutionSort: String, Identifiable {
    case date
    case price
    case name
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .date: return "日付順"
        case .price: return "金額順"
        case .name: return "名前順"
        case .all: return "すべてのサブスク"
        }
    }

    /// もとは日付順
    func sorted(_ payments: [SutionPayment]) -> [SutionPayment] {
        switch self {
        case .date, .all:
            return payments
        case .price:
            return payments.sorted { ($1.subscription.price, $0.date) < ($0.subscription.price, $1.date) }
        case .name:
            return payments.sorted { $0.subscription.name.localizedStandardCompare($1.subscription.name) == .orderedAscending }
        }
    }
}

/// 区切り線なし。スクロールで端に来た行は、ぼけて消える。
private struct SutionFadingRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollTransition(.interactive) { row, phase in
                row
                    .opacity(phase.isIdentity ? 1 : 0.2)
                    .blur(radius: phase.isIdentity ? 0 : 4)
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
    }
}

/// 1回分の支払い。名前の下に日付
private struct SutionPaymentRow: View {
    let payment: SutionPayment

    var body: some View {
        HStack(spacing: 12) {
            SutionIconView(icon: payment.subscription.icon, name: payment.subscription.name, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(payment.subscription.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(SutionDate.relative(payment.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(SutionMoney.yen(payment.subscription.price))
                .font(.body.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// 追加か編集か
enum SutionEditTarget: Identifiable, Hashable {
    case new
    case edit(UUID)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let id): return id.uuidString
        }
    }
}

/// iOS 26では赤いLiquid Glass、それより前は赤い円。
private struct SutionFABBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(.sutionRed).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(Color.sutionRed))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
    }
}

struct SutionRow: View {
    let subscription: SutionSubscription

    var body: some View {
        HStack(spacing: 12) {
            SutionIconView(icon: subscription.icon, name: subscription.name, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(subscription.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(subscription.genre.isEmpty ? "その他" : subscription.genre)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(SutionMoney.yen(subscription.price))
                    .font(.body.weight(.bold))
                    .monospacedDigit()
                Text(subscription.cycle.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// サブスクのアイコン。うすい灰色の影を付ける。
struct SutionIconView: View {
    let icon: SutionIcon
    let name: String
    var size: CGFloat = 40

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Group {
            switch icon {
            case .image(let file):
                if let image = SutionStore.shared.iconImage(file) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
            case .symbol(let symbol):
                Color(.secondarySystemBackground)
                    .overlay {
                        Image(systemName: symbol)
                            .font(.system(size: size * 0.48, weight: .medium))
                            .foregroundStyle(.primary)
                    }
            case .tinted(let symbol, let hex):
                Color(sutionHex: hex)
                    .overlay {
                        Image(systemName: symbol)
                            .font(.system(size: size * 0.48, weight: .medium))
                            .foregroundStyle(.white)
                    }
            case .none:
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.08), radius: size * 0.06, y: size * 0.03)
    }

    private var placeholder: some View {
        Color(.secondarySystemBackground)
            .overlay {
                Text(String(name.prefix(1)))
                    .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
    }
}

// MARK: - 記録（月ごとの支払い）

/// App Storeの購入履歴のように、これまでの支払いを月ごとに並べる。
struct SutionHistoryView: View {
    @ObservedObject private var store = SutionStore.shared

    var body: some View {
        let history = store.history()
        let months = Dictionary(grouping: history) { SutionDate.monthRange(of: $0.date).start }
        let keys = months.keys.sorted(by: >)
        Group {
            if history.isEmpty {
                ContentUnavailableView("まだ支払いがありません", systemImage: "clock.arrow.circlepath")
            } else {
                List {
                    ForEach(keys, id: \.self) { key in
                        let items = months[key] ?? []
                        Section {
                            ForEach(items) { payment in
                                HStack(spacing: 12) {
                                    SutionIconView(icon: payment.subscription.icon, name: payment.subscription.name, size: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(payment.subscription.name)
                                            .font(.body.weight(.semibold))
                                            .lineLimit(1)
                                        Text(SutionDate.short(payment.date))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(SutionMoney.yen(payment.subscription.price))
                                        .monospacedDigit()
                                }
                            }
                        } header: {
                            HStack {
                                Text(SutionDate.monthTitle(key))
                                Spacer()
                                Text(SutionMoney.yen(items.reduce(0) { $0 + $1.subscription.price }))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("記録")
        .navigationBarTitleDisplayMode(.inline)
    }
}
