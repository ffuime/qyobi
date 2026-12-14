import SwiftUI

/// Sution：シンプルなサブスク管理。タブは「リスト」「更新日」。
/// 右上は月ごとの支払いの記録（App Storeの購入履歴のような画面）、右下の赤いボタンで追加。
struct SutionView: View {
    @ObservedObject private var store = SutionStore.shared
    @State private var tab = SutionTab.list
    @State private var editing: SutionEditTarget?
    @State private var showHistory: Bool?

    var body: some View {
        TabView(selection: $tab) {
            Tab("リスト", systemImage: "list.bullet.indent", value: SutionTab.list) {
                SutionListTab(editing: $editing)
                    .overlay(alignment: .bottomTrailing) { fab }
                    .tint(.primary)
            }
            Tab("更新日", systemImage: "arrow.clockwise", value: SutionTab.calendar) {
                SutionCalendarTab()
                    .overlay(alignment: .bottomTrailing) { fab }
                    .tint(.primary)
            }
        }
        // 選んでいるタブの色
        .tint(.sutionRed)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("記録", systemImage: "backward.fill") { showHistory = true }
                    .tint(.primary)
            }
        }
        .sheet(item: $editing) { target in
            SutionEditor(target: target)
        }
        .qyobiDestination(item: $showHistory) { _ in
            SutionHistoryView()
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

enum SutionTab: Hashable {
    case list
    case calendar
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

// MARK: - リストタブ

struct SutionListTab: View {
    @ObservedObject private var store = SutionStore.shared
    @Binding var editing: SutionEditTarget?
    @State private var pendingDelete: SutionSubscription?

    private var sorted: [SutionSubscription] {
        store.subscriptions.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let monthPayments = store.payments(inMonthOf: Date())
        VStack(spacing: 0) {
            summary(monthPayments)
            if store.subscriptions.isEmpty {
                ContentUnavailableView(
                    "サブスクがありません",
                    systemImage: "creditcard",
                    description: Text("右下のボタンで追加できます。")
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(sorted) { sub in
                        // タップで編集
                        Button { editing = .edit(sub.id) } label: {
                            SutionRow(subscription: sub)
                        }
                        .foregroundStyle(.primary)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button { pendingDelete = sub } label: {
                                Label("削除", systemImage: "minus.circle.fill")
                            }
                            .tint(.sutionRed)
                        }
                    }
                }
                .listStyle(.plain)
                // 今月の支払いとリストのあいだに、1行ぶんの余白
                .contentMargins(.top, 60, for: .scrollContent)
                .contentMargins(.bottom, 100, for: .scrollContent)
            }
        }
        .alert(
            "「\(pendingDelete?.name ?? "")」を削除しますか？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
        ) {
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
            Button("削除", role: .destructive) {
                if let sub = pendingDelete { store.delete(sub.id) }
                pendingDelete = nil
            }
        }
    }

    /// 今月の支払い。画面の一番上から赤いグラデーションでつながり、スクロールしても残る。
    private func summary(_ payments: [SutionPayment]) -> some View {
        let total = payments.reduce(0) { $0 + $1.subscription.price }
        let yearly = Int(store.subscriptions.reduce(0.0) { $0 + Double($1.price) * $1.cycle.perYear }.rounded())
        return VStack(spacing: 6) {
            Text("今月の支払い")
                .font(.subheadline.weight(.semibold))
                .opacity(0.9)
            Text(SutionMoney.yen(total))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(SutionMoney.yen(yearly) + "/年")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .opacity(0.9)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 26)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 1.0, green: 0.42, blue: 0.42), Color(red: 0.86, green: 0.13, blue: 0.2)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .ignoresSafeArea(edges: .top)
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

// MARK: - 更新日タブ

struct SutionCalendarTab: View {
    @ObservedObject private var store = SutionStore.shared
    /// 今月から何ヶ月ずれているか
    @State private var page = 0
    private let pages = -120...120
    private let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    private var thisMonth: Date { SutionDate.monthRange(of: Date()).start }

    private func month(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: offset, to: thisMonth) ?? thisMonth
    }

    var body: some View {
        let shown = month(page)
        let payments = store.payments(inMonthOf: shown)
        // カレンダーは動かさず、下のリストだけスクロールする
        VStack(alignment: .leading, spacing: 0) {
            header(shown)
            weekdayRow
            // 左右スワイプで月が1つずつピタッと切り替わる
            TabView(selection: $page) {
                ForEach(pages, id: \.self) { offset in
                    SutionMonthGrid(month: self.month(offset))
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: SutionMonthGrid.height)
            // カレンダーとリストの境目の帯
            Rectangle()
                .fill(Color.sutionRed.opacity(0.1))
                .frame(height: 10)
            ScrollView {
                list(payments)
                    .padding(.top, 16)
                    .padding(.bottom, 100)
            }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    private func header(_ month: Date) -> some View {
        HStack {
            Text(SutionDate.monthTitle(month))
                .font(.title.weight(.bold))
                .contentTransition(.numericText())
                .animation(.snappy, value: page)
            Spacer()
            if page != 0 {
                Button {
                    withAnimation(.snappy) { page = 0 }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title3.weight(.semibold))
                }
                .accessibilityLabel("今月に戻る")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                Text(weekdays[i])
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(i == 0 ? Color.red : (i == 6 ? Color.blue : Color.primary))
                    .opacity(0.45)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    private func list(_ payments: [SutionPayment]) -> some View {
        let total = payments.reduce(0) { $0 + $1.subscription.price }
        return VStack(spacing: 0) {
            // 合計は一番上
            HStack(alignment: .firstTextBaseline) {
                Text("合計")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(SutionMoney.yen(total))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .padding(.bottom, 8)
            ForEach(payments) { payment in
                HStack(spacing: 12) {
                    SutionIconView(icon: payment.subscription.icon, name: payment.subscription.name, size: 40)
                    Text(payment.subscription.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(SutionDate.short(payment.date))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text(SutionMoney.yen(payment.subscription.price))
                        .font(.body.weight(.bold))
                        .monospacedDigit()
                        .frame(minWidth: 80, alignment: .trailing)
                }
                .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 20)
    }
}

/// 1ヶ月ぶんのカレンダー（6週間。前後の月の日も薄く出す）
struct SutionMonthGrid: View {
    let month: Date
    @ObservedObject private var store = SutionStore.shared

    static let rowHeight: CGFloat = 50
    static let height = rowHeight * 6

    /// 6週間ぶんの日付
    private var days: [Date] {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: month) // 1=日
        let start = cal.date(byAdding: .day, value: -(weekday - 1), to: month) ?? month
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let cal = Calendar.current
        let all = days
        let byDay = Dictionary(grouping: store.payments(from: all[0], to: cal.date(byAdding: .day, value: 1, to: all[41]) ?? all[41])) {
            cal.startOfDay(for: $0.date)
        }
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { week in
                HStack(alignment: .top, spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = all[week * 7 + i]
                        dayCell(day, column: i, payments: byDay[cal.startOfDay(for: day)] ?? [])
                    }
                }
                .frame(height: Self.rowHeight, alignment: .top)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func dayCell(_ day: Date, column: Int, payments: [SutionPayment]) -> some View {
        let cal = Calendar.current
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let color: Color = (column == 0 || JapaneseHolidays.isHoliday(day)) ? .red : (column == 6 ? .blue : .primary)
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(cal.component(.day, from: day))")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(color.opacity(inMonth ? 1 : 0.3))
                .padding(.leading, 2)
            Rectangle()
                .fill(Color.primary.opacity(inMonth ? 0.12 : 0.06))
                .frame(height: 1)
            HStack(spacing: -5) {
                ForEach(payments.prefix(3)) { payment in
                    SutionIconView(icon: payment.subscription.icon, name: payment.subscription.name, size: 20)
                }
            }
            // アイコンがない日も同じ高さにして、日付の位置をそろえる
            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
            .opacity(inMonth ? 1 : 0.4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

// MARK: - ウィジェット

struct SutionWidget: View {
    @ObservedObject private var store = SutionStore.shared

    var body: some View {
        let total = store.payments(inMonthOf: Date()).reduce(0) { $0 + $1.subscription.price }
        let next = store.subscriptions
            .compactMap { sub in sub.nextPayment().map { (sub, $0) } }
            .min { $0.1 < $1.1 }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("今月の支払い")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(SutionMoney.yen(total))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
            }
            if let next {
                let sub = next.0
                let date = next.1
                HStack(spacing: 8) {
                    SutionIconView(icon: sub.icon, name: sub.name, size: 22)
                    Text("次の更新：\(sub.name)")
                        .lineLimit(1)
                    Spacer()
                    Text("\(SutionDate.short(date))  \(SutionMoney.yen(sub.price))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.subheadline)
            } else {
                Text("まだサブスクがありません")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
