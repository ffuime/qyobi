import SwiftUI
import UIKit

// MARK: - 請求サイクル

enum SutionCycleUnit: String, Codable, Hashable {
    case week
    case month
    case year
}

/// 請求サイクル。/月、/年、/2週間、/4ヶ月、/3年 など。
struct SutionCycle: Codable, Hashable {
    var unit: SutionCycleUnit
    var count: Int

    static let monthly = SutionCycle(unit: .month, count: 1)
    static let yearly = SutionCycle(unit: .year, count: 1)

    var label: String {
        switch unit {
        case .week: return "/\(count)週間"
        case .month: return count == 1 ? "/月" : "/\(count)ヶ月"
        case .year: return count == 1 ? "/年" : "/\(count)年"
        }
    }

    /// 1年あたりの回数
    var perYear: Double {
        switch unit {
        case .week: return 365.0 / 7.0 / Double(count)
        case .month: return 12.0 / Double(count)
        case .year: return 1.0 / Double(count)
        }
    }

    /// 基準日から k 回ぶん進めた日（k は負でもよい）。月末は自動で丸める。
    func date(_ k: Int, from anchor: Date) -> Date {
        let cal = Calendar.current
        switch unit {
        case .week: return cal.date(byAdding: .day, value: 7 * count * k, to: anchor) ?? anchor
        case .month: return cal.date(byAdding: .month, value: count * k, to: anchor) ?? anchor
        case .year: return cal.date(byAdding: .year, value: count * k, to: anchor) ?? anchor
        }
    }
}

// MARK: - アイコン

enum SutionIcon: Codable, Hashable {
    case none
    /// アプリの中に保存した画像（App Storeから取ったものも、自分の画像も）
    case image(String)
    case symbol(String)
    /// SF Symbolと背景色（色は "#RRGGBB"）
    case tinted(String, String)
}

// MARK: - サブスク

struct SutionSubscription: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var icon: SutionIcon = .none
    var price: Int
    var cycle: SutionCycle = .monthly
    var genre: String = "その他"
    /// 更新日（支払う日）。この日から、サイクルごとに支払う。
    var renewal: Date
    /// 無料トライアル中。終了日の翌日が最初の支払い（renewal はそれに合わせる）。
    var trial = false
    var trialEnd: Date = Date()
    var memo = ""
    var created = Date()

    /// 最初の支払い日。これより前は支払わない。
    var firstPayment: Date {
        Calendar.current.startOfDay(for: renewal)
    }

    /// [from, to) のあいだの支払い日
    func payments(from: Date, to: Date) -> [Date] {
        let start = firstPayment
        let lower = max(from, start)
        guard lower < to else { return [] }
        // おおよその回数から始めて、範囲に入るところを探す
        var k = 0
        while cycle.date(k, from: start) < lower { k += 1 }
        var result: [Date] = []
        var date = cycle.date(k, from: start)
        while date < to {
            result.append(date)
            k += 1
            date = cycle.date(k, from: start)
        }
        return result
    }

    /// 今日以降でいちばん近い支払い日
    func nextPayment(after day: Date = Date()) -> Date? {
        let today = Calendar.current.startOfDay(for: day)
        let far = Calendar.current.date(byAdding: .year, value: 11, to: today) ?? today
        return payments(from: today, to: far).first
    }
}

/// ある日の1回分の支払い
struct SutionPayment: Identifiable, Hashable {
    let subscription: SutionSubscription
    let date: Date

    var id: String { "\(subscription.id.uuidString)-\(date.timeIntervalSince1970)" }
}

// MARK: - 保存

/// サブスクとジャンルの保存。Application Support/Sution に置く。
final class SutionStore: ObservableObject {
    static let shared = SutionStore()

    static let defaultGenres = ["音楽", "動画", "AI", "クラウド", "ゲーム", "ニュース", "仕事", "その他"]

    @Published private(set) var subscriptions: [SutionSubscription] = []
    @Published private(set) var customGenres: [String] = []

    var genres: [String] {
        Self.defaultGenres + customGenres.filter { !Self.defaultGenres.contains($0) }
    }

    private struct SaveData: Codable {
        var subscriptions: [SutionSubscription]
        var customGenres: [String]
    }

    private let folder: URL
    let iconsURL: URL
    private var dataURL: URL { folder.appendingPathComponent("data.json") }

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Sution", isDirectory: true)
        iconsURL = folder.appendingPathComponent("icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: iconsURL, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: dataURL),
              let saved = try? JSONDecoder().decode(SaveData.self, from: data) else { return }
        subscriptions = saved.subscriptions
        customGenres = saved.customGenres
    }

    private func save() {
        let saved = SaveData(subscriptions: subscriptions, customGenres: customGenres)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: dataURL, options: .atomic)
    }

    func subscription(_ id: UUID) -> SutionSubscription? {
        subscriptions.first { $0.id == id }
    }

    /// 追加または更新
    func upsert(_ subscription: SutionSubscription) {
        if let index = subscriptions.firstIndex(where: { $0.id == subscription.id }) {
            subscriptions[index] = subscription
        } else {
            subscriptions.append(subscription)
        }
        save()
    }

    func delete(_ id: UUID) {
        if let old = subscription(id), case .image(let file) = old.icon {
            try? FileManager.default.removeItem(at: iconsURL.appendingPathComponent(file))
        }
        subscriptions.removeAll { $0.id == id }
        save()
    }

    func addGenre(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !genres.contains(trimmed) else { return }
        customGenres.append(trimmed)
        save()
    }

    /// 画像を保存してファイル名を返す
    func storeIcon(_ image: UIImage) -> String? {
        let size = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        let scaled = renderer.image { _ in
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(
                x: (size.width - drawn.width) / 2,
                y: (size.height - drawn.height) / 2,
                width: drawn.width,
                height: drawn.height
            ))
        }
        guard let data = scaled.pngData() else { return nil }
        let name = UUID().uuidString + ".png"
        do {
            try data.write(to: iconsURL.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// ファイル名は毎回新しく付けるので、一度読んだものは使い回せる
    private let iconCache = NSCache<NSString, UIImage>()

    func iconImage(_ file: String) -> UIImage? {
        if let cached = iconCache.object(forKey: file as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: iconsURL.appendingPathComponent(file).path) else { return nil }
        iconCache.setObject(image, forKey: file as NSString)
        return image
    }

    // MARK: 集計

    /// [from, to) の支払い（日付順）
    func payments(from: Date, to: Date) -> [SutionPayment] {
        subscriptions
            .flatMap { sub in sub.payments(from: from, to: to).map { SutionPayment(subscription: sub, date: $0) } }
            .sorted { ($0.date, $0.subscription.name) < ($1.date, $1.subscription.name) }
    }

    /// その月の支払い
    func payments(inMonthOf day: Date) -> [SutionPayment] {
        let range = SutionDate.monthRange(of: day)
        return payments(from: range.start, to: range.end)
    }

    /// 今日までの支払い（記録用、新しい順）
    func history(until day: Date = Date()) -> [SutionPayment] {
        guard let earliest = subscriptions.map(\.firstPayment).min() else { return [] }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: day)) ?? day
        return payments(from: earliest, to: end).reversed()
    }
}

// MARK: - 日付と金額

enum SutionDate {
    static func monthRange(of day: Date) -> (start: Date, end: Date) {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: day)) ?? day
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? day
        return (start, end)
    }

    /// 今月から `offset` ヶ月ずれた月の1日
    static func month(_ offset: Int) -> Date {
        let start = monthRange(of: Date()).start
        return Calendar.current.date(byAdding: .month, value: offset, to: start) ?? start
    }

    /// 12月18日
    static func monthDay(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: day)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    /// 「明日 12月18日」「月曜日 12月21日」
    static func relative(_ day: Date) -> String {
        let cal = Calendar.current
        let prefix: String
        if cal.isDateInToday(day) {
            prefix = "今日"
        } else if cal.isDateInTomorrow(day) {
            prefix = "明日"
        } else {
            prefix = ["日", "月", "火", "水", "木", "金", "土"][cal.component(.weekday, from: day) - 1] + "曜日"
        }
        return prefix + " " + monthDay(day)
    }

    static func monthTitle(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: day)
        return "\(c.year ?? 0)年\(c.month ?? 0)月"
    }

    /// 1/6 のような短い日付
    static func short(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: day)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }
}

enum SutionMoney {
    static func yen(_ value: Int) -> String {
        "¥" + value.formatted(.number.grouping(.automatic))
    }
}

/// 日本の祝日（振替休日・国民の休日を含む）。カレンダーの日付を赤くするのに使う。
enum JapaneseHolidays {
    static func isHoliday(_ day: Date) -> Bool {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day, .weekday], from: day)
        guard let y = c.year, let m = c.month, let d = c.day else { return false }
        if isBaseHoliday(y, m, d) { return true }
        // 振替休日：日曜の祝日のあと、最初の祝日でない日
        var back = 1
        while let prev = cal.date(byAdding: .day, value: -back, to: day) {
            let p = cal.dateComponents([.year, .month, .day, .weekday], from: prev)
            guard let py = p.year, let pm = p.month, let pd = p.day, isBaseHoliday(py, pm, pd) else { break }
            if p.weekday == 1 { return true }
            back += 1
        }
        // 国民の休日：前後が祝日の平日
        if let prev = cal.date(byAdding: .day, value: -1, to: day),
           let next = cal.date(byAdding: .day, value: 1, to: day) {
            let p = cal.dateComponents([.year, .month, .day], from: prev)
            let n = cal.dateComponents([.year, .month, .day], from: next)
            if c.weekday != 1,
               isBaseHoliday(p.year ?? 0, p.month ?? 0, p.day ?? 0),
               isBaseHoliday(n.year ?? 0, n.month ?? 0, n.day ?? 0) {
                return true
            }
        }
        return false
    }

    private static func isBaseHoliday(_ y: Int, _ m: Int, _ d: Int) -> Bool {
        switch (m, d) {
        case (1, 1), (2, 11), (4, 29), (5, 3), (5, 4), (5, 5), (8, 11), (11, 3), (11, 23):
            return true
        case (2, 23):
            return y >= 2020
        default:
            break
        }
        if m == 1 && d == nthMonday(y, 1, 2) { return true }   // 成人の日
        if m == 7 && d == nthMonday(y, 7, 3) { return true }   // 海の日
        if m == 9 && d == nthMonday(y, 9, 3) { return true }   // 敬老の日
        if m == 10 && d == nthMonday(y, 10, 2) { return true } // スポーツの日
        let shift = Double(y - 1980)
        let leap = (y - 1980) / 4
        if m == 3 && d == Int(20.8431 + 0.242194 * shift) - leap { return true } // 春分の日
        if m == 9 && d == Int(23.2488 + 0.242194 * shift) - leap { return true } // 秋分の日
        return false
    }

    private static func nthMonday(_ y: Int, _ m: Int, _ n: Int) -> Int {
        let cal = Calendar(identifier: .gregorian)
        guard let first = cal.date(from: DateComponents(year: y, month: m, day: 1)) else { return 0 }
        let weekday = cal.component(.weekday, from: first) // 1=日, 2=月
        let firstMonday = 1 + (9 - weekday) % 7
        return firstMonday + 7 * (n - 1)
    }
}

extension Color {
    /// "#RRGGBB" から
    init(sutionHex hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x8E8E93
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// Sutionの赤（#FF4A4B）
    static let sutionRed = Color(sutionHex: "#FF4A4B")
}
