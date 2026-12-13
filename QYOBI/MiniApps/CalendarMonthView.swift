import SwiftUI

enum CalendarSettings {
    /// 1 = 日曜はじまり, 2 = 月曜はじまり（Calendar.firstWeekday と同じ値）
    static let weekStartKey = "calendar.weekStart"
}

/// ダミーアプリ：今月だけを表示するカレンダー。
struct CalendarMonthView: View {
    @State private var showSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(MonthGrid.title(for: Date()))
                .font(.largeTitle.weight(.bold))
                .padding(.horizontal, 8)
            MonthGrid()
            Spacer()
        }
        .padding()
        .navigationTitle("カレンダー")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("カレンダーの設定", systemImage: "gearshape") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) {
            CalendarSettingsView()
        }
    }
}

struct CalendarSettingsView: View {
    @AppStorage(CalendarSettings.weekStartKey) private var weekStart = 1

    var body: some View {
        MiniAppSettingsSheet(title: "カレンダーの設定") {
            Section("週の始まり") {
                Picker("週の始まり", selection: $weekStart) {
                    Text("日曜日").tag(1)
                    Text("月曜日").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}

/// ウィジェットタブ用：今月を小さく表示する。
struct CalendarWidget: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(MonthGrid.title(for: Date()))
                .font(.subheadline.weight(.semibold))
            MonthGrid(compact: true)
        }
    }
}

/// 今月の日付を曜日の列に並べたグリッド。
struct MonthGrid: View {
    var compact = false
    @AppStorage(CalendarSettings.weekStartKey) private var weekStart = 1

    private static let weekdaySymbols = ["日", "月", "火", "水", "木", "金", "土"]

    static func title(for date: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        return "\(String(year))年\(month)月"
    }

    var body: some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = weekStart
        let today = Date()
        let todayDay = calendar.component(.day, from: today)
        // 列の並び（1=日曜 … 7=土曜）
        let columnWeekdays = (0..<7).map { (weekStart - 1 + $0) % 7 + 1 }
        let cells = monthCells(calendar: calendar, date: today)
        let cellSize: CGFloat = compact ? 28 : 40
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        return VStack(spacing: compact ? 4 : 10) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(columnWeekdays, id: \.self) { weekday in
                    Text(Self.weekdaySymbols[weekday - 1])
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(color(for: weekday))
                }
            }
            LazyVGrid(columns: columns, spacing: compact ? 2 : 10) {
                ForEach(cells.indices, id: \.self) { i in
                    if let day = cells[i] {
                        let isToday = day == todayDay
                        Text("\(day)")
                            .font((compact ? Font.caption : Font.body).monospacedDigit().weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? Color(.systemBackground) : color(for: columnWeekdays[i % 7]))
                            .frame(width: cellSize, height: cellSize)
                            .background(Circle().fill(isToday ? Color.primary : Color.clear))
                    } else {
                        Color.clear.frame(height: cellSize)
                    }
                }
            }
        }
    }

    /// 1日の曜日まで空白を入れた、その月の日付の並び。
    private func monthCells(calendar: Calendar, date: Date) -> [Int?] {
        guard let interval = calendar.dateInterval(of: .month, for: date),
              let days = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + days.map { Optional($0) }
    }

    private func color(for weekday: Int) -> Color {
        switch weekday {
        case 1: .red
        case 7: .blue
        default: .primary
        }
    }
}
