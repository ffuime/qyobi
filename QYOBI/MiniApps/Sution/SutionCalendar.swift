import SwiftUI

/// リングでとじた壁かけカレンダー。< > か上下のスワイプで、紙をめくって月を移る。
/// めくる動きは `SutionPageCurl.metal`。紙は「めくる紙」と「その下の紙」の2枚だけを重ねる。
struct SutionCalendarCard: View {
    /// 今月から何ヶ月ずれているか。紙がめくり終わってから変わる。
    @Binding var page: Int
    /// タップして選んだ日
    @Binding var selected: Date?

    @ObservedObject private var store = SutionStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var width: CGFloat = 0
    @State private var turn: Turn?
    @State private var flips = 0
    @GestureState private var isDragging = false

    /// めくっている途中の状態。progress は 0 で閉じたまま、1 でめくり終わり。前の月へ戻るときは 1 から 0。
    private struct Turn {
        let id = UUID()
        let origin: Int
        let target: Int
        var from: Double
        var to: Double
        /// 指で動かしているあいだは nil
        var started: Date?
        var duration = 0.0

        var forward: Bool { target > origin }
        /// 上でめくれる紙と、その下に見える紙
        var turning: Int { min(origin, target) }
        var beneath: Int { max(origin, target) }

        func progress(at date: Date) -> Double {
            guard let started else { return from }
            let t = min(1, max(0, date.timeIntervalSince(started) / max(duration, 0.01)))
            let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            return from + (to - from) * eased
        }
    }

    /// めくれた紙がリングの上へ出るぶんの余白
    private static let overhang: CGFloat = 200
    private static let side: CGFloat = 16
    private static let turnDuration = 0.8
    private static let height = SutionCalendarPage.height

    var body: some View {
        ZStack(alignment: .top) {
            sheets
            paper(turn?.beneath ?? page)
            rings
            if let turn {
                let turning = paper(turn.turning)
                TimelineView(.animation(paused: turn.started == nil)) { context in
                    turning
                        .equatable()
                        .padding(.top, Self.overhang)
                        .padding(.horizontal, Self.side)
                        // 余白まで描けるように、見えない下地を敷く
                        .background(Color.black.opacity(0.004))
                        .layerEffect(
                            ShaderLibrary.sutionPageCurl(
                                .float4(Self.side, Self.overhang, width, Self.height),
                                .float(turn.progress(at: context.date)),
                                .float(colorScheme == .dark ? 1 : 0)
                            ),
                            maxSampleOffset: CGSize(width: 40, height: Self.height + Self.overhang)
                        )
                        .padding(.top, -Self.overhang)
                        .padding(.horizontal, -Self.side)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .frame(height: Self.height, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .gesture(drag)
        .onChange(of: isDragging) { _, dragging in
            guard !dragging else { return }
            // 指の操作が途中で打ち切られたら、もとの月へ戻す
            Task { @MainActor in
                if turn != nil, turn?.started == nil { settle(commit: false) }
            }
        }
        // 紙の動きは自前なので、金額や一覧のアニメーションは受けつけない
        .transaction { $0.animation = nil }
        .qyobiHaptic(.impact(weight: .light), trigger: flips)
        .accessibilityElement(children: .contain)
    }

    // MARK: 部品

    private func paper(_ offset: Int) -> SutionCalendarPage {
        let month = SutionDate.month(offset)
        return SutionCalendarPage(
            month: month,
            today: Calendar.current.startOfDay(for: Date()),
            payments: store.payments(inMonthOf: month),
            selected: selected,
            showsReturn: offset != 0,
            onStep: { go(by: $0) },
            onReturn: { go(to: 0) },
            onSelect: { day in
                guard turn == nil else { return }
                Haptics.selection()
                withAnimation(.snappy) { selected = selected == day ? nil : day }
            }
        )
    }

    /// 下に重なっている紙
    private var sheets: some View {
        ZStack(alignment: .top) {
            ForEach([2, 1], id: \.self) { index in
                RoundedRectangle(cornerRadius: SutionCalendarPage.corner, style: .continuous)
                    .fill(Color.sutionPaper)
                    .overlay {
                        RoundedRectangle(cornerRadius: SutionCalendarPage.corner, style: .continuous)
                            .fill(Color.black.opacity(0.05 * Double(index)))
                    }
                    .frame(height: Self.height)
                    .offset(y: CGFloat(index) * 4)
            }
        }
        .shadow(color: .black.opacity(0.10), radius: 14, y: 8)
    }

    /// 金属のリング
    private var rings: some View {
        HStack(spacing: 0) {
            ForEach(0..<11, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                ZStack(alignment: .bottom) {
                    // 紙の穴
                    Circle()
                        .fill(Color.black.opacity(0.35))
                        .frame(width: 8, height: 8)
                        .offset(y: 2)
                    Capsule()
                        .fill(LinearGradient(
                            colors: [Color(white: 0.55), Color(white: 0.93), Color(white: 0.62), Color(white: 0.42)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: 5, height: 20)
                        .shadow(color: .black.opacity(0.2), radius: 1, x: 1, y: 1)
                }
            }
        }
        .padding(.horizontal, 26)
        .offset(y: -12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: めくる

    /// 上へスワイプで次の月、下へスワイプで前の月。指の動きに紙がついてくる。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                let dy = value.translation.height
                if turn == nil {
                    guard abs(dy) > abs(value.translation.width) else { return }
                    let forward = dy < 0
                    let start = forward ? 0.0 : 1.0
                    turn = Turn(origin: page, target: page + (forward ? 1 : -1), from: start, to: start)
                }
                guard let current = turn, current.started == nil else { return }
                let amount = pulled(dy, forward: current.forward)
                turn?.from = current.forward ? amount : 1 - amount
            }
            .onEnded { value in
                guard let current = turn, current.started == nil else { return }
                let amount = pulled(value.translation.height, forward: current.forward)
                let predicted = pulled(value.predictedEndTranslation.height, forward: current.forward)
                settle(commit: amount > 0.4 || predicted > 0.6)
            }
    }

    private func pulled(_ dy: CGFloat, forward: Bool) -> Double {
        min(1, max(0, Double((forward ? -dy : dy) / (Self.height * 1.1))))
    }

    /// 指をはなしたあと、めくりきるか、もとへ戻す
    private func settle(commit: Bool) {
        guard var current = turn, current.started == nil else { return }
        current.to = commit == current.forward ? 1 : 0
        current.duration = max(0.25, Self.turnDuration * abs(current.to - current.from))
        current.started = .now
        turn = current
        if commit { flips += 1 }
        finish(current, commit: commit)
    }

    private func go(by step: Int) {
        // めくっている途中なら、行き先からさらに進む
        go(to: (turn?.target ?? page) + step)
    }

    private func go(to target: Int) {
        if let turn { land(on: turn.target) }
        guard target != page else { return }
        flips += 1
        if reduceMotion {
            land(on: target)
            return
        }
        let forward = target > page
        let next = Turn(
            origin: page,
            target: target,
            from: forward ? 0 : 1,
            to: forward ? 1 : 0,
            started: .now,
            duration: Self.turnDuration
        )
        turn = next
        finish(next, commit: true)
    }

    private func finish(_ current: Turn, commit: Bool) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(current.duration))
            // 途中で次のめくりが始まっていたら、もう済んでいる
            guard turn?.id == current.id else { return }
            land(on: commit ? current.target : current.origin)
        }
    }

    private func land(on target: Int) {
        turn = nil
        guard target != page else { return }
        withAnimation(.smooth(duration: 0.5)) {
            page = target
            selected = nil
        }
    }
}

// MARK: - 1ヶ月ぶんの紙

struct SutionCalendarPage: View, Equatable {
    let month: Date
    let today: Date
    let payments: [SutionPayment]
    let selected: Date?
    let showsReturn: Bool
    var onStep: (Int) -> Void
    var onReturn: () -> Void
    var onSelect: (Date) -> Void

    static let height: CGFloat = 318
    static let corner: CGFloat = 20
    private static let gridHeight: CGFloat = 222
    private static let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    /// めくっているあいだ、中身が同じなら描き直さない
    nonisolated static func == (a: SutionCalendarPage, b: SutionCalendarPage) -> Bool {
        a.month == b.month && a.today == b.today && a.payments == b.payments
            && a.selected == b.selected && a.showsReturn == b.showsReturn
    }

    /// その月が入る週だけ（4〜6週）。前後の月の日も含む。
    private var days: [Date] {
        let cal = Calendar.current
        let lead = cal.component(.weekday, from: month) - 1
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let weeks = (lead + count + 6) / 7
        let start = cal.date(byAdding: .day, value: -lead, to: month) ?? month
        return (0..<weeks * 7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let cal = Calendar.current
        let all = days
        let weeks = all.count / 7
        let byDay = Dictionary(grouping: payments) { cal.startOfDay(for: $0.date) }
        VStack(spacing: 0) {
            header
                .padding(.top, 14)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                    Text(Self.weekdays[column])
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(column == 0 ? Color.red : (column == 6 ? Color.blue : Color.primary))
                        .opacity(0.45)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 20)
            VStack(spacing: 0) {
                ForEach(0..<weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let day = all[week * 7 + column]
                            cell(day, column: column, payments: byDay[cal.startOfDay(for: day)] ?? [])
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(height: Self.gridHeight)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(Color.sutionPaper, in: RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
    }

    private var header: some View {
        let parts = Calendar.current.dateComponents([.year, .month], from: month)
        return HStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(parts.month ?? 0)月")
                    .font(.title3.weight(.bold))
                Text(String(parts.year ?? 0))
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 10)
            .accessibilityElement(children: .combine)
            Spacer()
            if showsReturn {
                button("arrow.uturn.backward", label: "今月に戻る", action: onReturn)
            }
            button("chevron.left", label: "前の月") { onStep(-1) }
            button("chevron.right", label: "次の月") { onStep(1) }
        }
        .frame(height: 44)
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func cell(_ day: Date, column: Int, payments: [SutionPayment]) -> some View {
        let cal = Calendar.current
        let number = cal.component(.day, from: day)
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let isToday = cal.isDate(day, inSameDayAs: today)
        let color: Color = (column == 0 || JapaneseHolidays.isHoliday(day)) ? .red : (column == 6 ? .blue : .primary)
        if !payments.isEmpty {
            Button { onSelect(cal.startOfDay(for: day)) } label: {
                SutionDayIcons(
                    payments: payments,
                    number: number,
                    paid: day < today,
                    isToday: isToday,
                    selected: selected.map { cal.isDate($0, inSameDayAs: day) } ?? false
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(number)日、\(payments.map(\.subscription.name).joined(separator: "、"))")
        } else {
            Text("\(number)")
                .font(.system(size: 15, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color(.systemBackground) : color.opacity(inMonth ? 1 : 0.25))
                .background {
                    if isToday {
                        Circle()
                            .fill(Color.primary)
                            .frame(width: 30, height: 30)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 支払い日のアイコン。右下に小さな日付、支払い済みならチェック。2件以上は少しずらして重ねる。
private struct SutionDayIcons: View {
    let payments: [SutionPayment]
    let number: Int
    let paid: Bool
    let isToday: Bool
    let selected: Bool

    private static let size: CGFloat = 28

    var body: some View {
        let shown = Array(payments.prefix(3))
        ZStack {
            // 先頭のものがいちばん手前
            ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { index, payment in
                SutionIconView(icon: payment.subscription.icon, name: payment.subscription.name, size: Self.size)
                    .offset(
                        x: CGFloat(index) * 5 - CGFloat(shown.count - 1) * 2.5,
                        y: CGFloat(index) * -4 + CGFloat(shown.count - 1) * 2
                    )
            }
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary, lineWidth: 2)
                    .padding(-5)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 1) {
                if paid {
                    Image(systemName: "checkmark")
                        .font(.system(size: 6, weight: .black))
                        .foregroundStyle(.green)
                }
                Text("\(number)")
                    .font(.system(size: 9, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color(.systemBackground) : Color.primary)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(isToday ? Color.primary : Color.sutionPaper, in: Capsule())
            .fixedSize()
            .offset(x: 6, y: 5)
        }
    }
}

extension Color {
    /// カレンダーの紙。ライトは白、ダークは濃い灰色
    static let sutionPaper = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.14, alpha: 1) : .white
    })
}
