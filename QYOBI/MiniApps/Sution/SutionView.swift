import SwiftUI

/// Sution：シンプルなサブスク管理。タブは「リスト」「更新日」。
/// 左上は月ごとの支払いの記録（App Storeの購入履歴のような画面）、右下の赤いボタンで追加。
struct SutionView: View {
    @ObservedObject private var store = SutionStore.shared
    @State private var tab = SutionTab.list
    @State private var editing: SutionEditTarget?
    @State private var showHistory: Bool?

    var body: some View {
        TabView(selection: $tab) {
            Tab("リスト", systemImage: "list.bullet", value: SutionTab.list) {
                SutionListTab(editing: $editing)
                    .overlay(alignment: .bottomTrailing) { fab }
            }
            Tab("更新日", systemImage: "arrow.clockwise", value: SutionTab.calendar) {
                SutionCalendarTab()
                    .overlay(alignment: .bottomTrailing) { fab }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("記録", systemImage: "backward.fill") { showHistory = true }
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
            content.glassEffect(.regular.tint(.red).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(Color.red))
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
                        SutionRow(subscription: sub)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button { pendingDelete = sub } label: {
                                    Label("削除", systemImage: "trash.fill")
                                }
                                .tint(.red)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button { editing = .edit(sub.id) } label: {
                                    Label("編集", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                    }
                }
                .listStyle(.plain)
                .contentMargins(.bottom, 100, for: .scrollContent)
            }
        }
        .confirmationDialog(
            "「\(pendingDelete?.name ?? "")」を削除しますか？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) {
                if let sub = pendingDelete { store.delete(sub.id) }
                pendingDelete = nil
            }
        }
    }

    /// 今月の支払い。画面の一番上から赤いグラデーションでつながり、スクロールしても残る。
    private func summary(_ payments: [SutionPayment]) -> some View {
        let total = payments.reduce(0) { $0 + $1.subscription.price }
        return VStack(spacing: 6) {
            Text("今月の支払い")
                .font(.subheadline.weight(.semibold))
                .opacity(0.9)
            Text(SutionMoney.yen(total))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text("\(payments.count)件")
                .font(.footnote)
                .opacity(0.85)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 26)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 1.0, green: 0.36, blue: 0.36), Color(red: 0.84, green: 0.11, blue: 0.2)],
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
            Text(subscription.name)
                .font(.body.weight(.semibold))
                .lineLimit(1)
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
    @State private var month = SutionDate.monthRange(of: Date()).start
    private let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    private var isCurrentMonth: Bool {
        Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        let payments = store.payments(inMonthOf: month)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                weekdayRow
                grid(payments)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 30)
                            .onEnded { value in
                                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                move(value.translation.width < 0 ? 1 : -1)
                            }
                    )
                list(payments)
                    .padding(.top, 28)
            }
            .padding(.bottom, 100)
        }
    }

    private var header: some View {
        HStack {
            Text(SutionDate.monthTitle(month))
                .font(.title.weight(.bold))
                .contentTransition(.numericText())
            Spacer()
            if !isCurrentMonth {
                Button {
                    withAnimation(.snappy) { month = SutionDate.monthRange(of: Date()).start }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title3.weight(.semibold))
                }
                .accessibilityLabel("今月に戻る")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                Text(weekdays[i])
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(i == 0 ? Color.red : (i == 6 ? Color.blue : Color.primary))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    /// 6週間ぶんの日付（前後の月を含む）
    private var days: [Date] {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: month) // 1=日
        let start = cal.date(byAdding: .day, value: -(weekday - 1), to: month) ?? month
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private func grid(_ payments: [SutionPayment]) -> some View {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: payments) { cal.startOfDay(for: $0.date) }
        let all = days
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { week in
                HStack(spacing: 8) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = all[week * 7 + i]
                        dayCell(day, column: i, payments: byDay[cal.startOfDay(for: day)] ?? [])
                    }
                }
            }
        }
        .padding(.horizontal, 6)
    }

    private func dayCell(_ day: Date, column: Int, payments: [SutionPayment]) -> some View {
        let cal = Calendar.current
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let color: Color = (column == 0 || JapaneseHolidays.isHoliday(day)) ? .red : (column == 6 ? .blue : .primary)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(cal.component(.day, from: day))")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(color.opacity(inMonth ? 1 : 0.35))
                .padding(.leading, 2)
            Rectangle()
                .fill(Color.primary.opacity(inMonth ? 0.15 : 0.07))
                .frame(height: 1)
            HStack(spacing: -6) {
                ForEach(payments.prefix(3)) { payment in
                    SutionIconView(icon: payment.subscription.icon, name: payment.subscription.name, size: 24)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .opacity(inMonth ? 1 : 0.4)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
    }

    private func list(_ payments: [SutionPayment]) -> some View {
        let total = payments.reduce(0) { $0 + $1.subscription.price }
        return VStack(spacing: 0) {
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
            HStack(alignment: .firstTextBaseline) {
                Spacer()
                Text("合計")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(SutionMoney.yen(total))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 20)
    }

    private func move(_ delta: Int) {
        withAnimation(.snappy) {
            month = Calendar.current.date(byAdding: .month, value: delta, to: month) ?? month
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
