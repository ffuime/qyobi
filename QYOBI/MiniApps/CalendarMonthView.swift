import SwiftUI

/// ダミーアプリ：今月だけを表示するカレンダー。
struct CalendarMonthView: View {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "ja_JP")
        c.firstWeekday = 1
        return c
    }()
    private let weekdays = ["日", "月", "火", "水", "木", "金", "土"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let today = Date()
        let year = calendar.component(.year, from: today)
        let month = calendar.component(.month, from: today)
        let todayDay = calendar.component(.day, from: today)
        let cells = monthCells(for: today)

        VStack(alignment: .leading, spacing: 20) {
            Text("\(String(year))年\(month)月")
                .font(.largeTitle.weight(.bold))
                .padding(.horizontal, 8)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(weekdays.indices, id: \.self) { i in
                    Text(weekdays[i])
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(weekdayColor(i))
                }
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(cells.indices, id: \.self) { i in
                    if let day = cells[i] {
                        let isToday = day == todayDay
                        Text("\(day)")
                            .font(.body.monospacedDigit().weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? Color(.systemBackground) : weekdayColor(i % 7))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(isToday ? Color.primary : Color.clear))
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }

            Spacer()
        }
        .padding()
        .navigationTitle("カレンダー")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 1日の曜日まで空白を入れた、その月の日付の並び。
    private func monthCells(for date: Date) -> [Int?] {
        guard let interval = calendar.dateInterval(of: .month, for: date),
              let days = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + days.map { Optional($0) }
    }

    private func weekdayColor(_ index: Int) -> Color {
        switch index {
        case 0: .red
        case 6: .blue
        default: .primary
        }
    }
}
