import SwiftUI

/// Goのプリセット。名前と、時刻（HH:mm、早い順）を10個まで。
/// 名前を付けずに保存したものは一時的なプリセットで、24時間で消える。
struct GoPreset: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var times: [String]
    var createdAt: Date

    static let temporaryName = "temp"
    static let maxTimes = 10

    var isTemporary: Bool { name == Self.temporaryName }
}

struct GoState: Codable, Equatable {
    var presets: [GoPreset] = []
    var selected: String?
}

/// 保存と、次の時刻の計算
enum GoData {
    private static let key = "go.state"
    static let temporaryLifetime: TimeInterval = 24 * 60 * 60

    static func load() -> GoState {
        guard let data = UserDefaults.standard.data(forKey: key),
              var state = try? JSONDecoder().decode(GoState.self, from: data)
        else { return GoState() }
        expireTemporary(&state)
        return state
    }

    static func save(_ state: GoState) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// 1日たった一時的なプリセットを消す。変わったかどうかを返す。
    @discardableResult
    static func expireTemporary(_ state: inout GoState, now: Date = .now) -> Bool {
        let before = state.presets.count
        state.presets.removeAll { $0.isTemporary && now.timeIntervalSince($0.createdAt) >= temporaryLifetime }
        if !state.presets.contains(where: { $0.id == state.selected }) {
            state.selected = ordered(state.presets).first?.id
        }
        return state.presets.count != before
    }

    /// 一時的なものが先、あとは保存した順
    static func ordered(_ presets: [GoPreset]) -> [GoPreset] {
        presets.filter(\.isTemporary) + presets.filter { !$0.isTemporary }
    }

    /// `now` の次に来る時刻。今日もう過ぎた時刻は明日のものとして数える。
    static func nextTarget(for preset: GoPreset, now: Date = .now) -> (date: Date, time: String)? {
        let calendar = Calendar.current
        return preset.times.compactMap { time -> (Date, String)? in
            guard let (hour, minute) = parse(time),
                  var date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)
            else { return nil }
            if date <= now { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }
            return (date, time)
        }
        .min { $0.0 < $1.0 }
        .map { (date: $0.0, time: $0.1) }
    }

    static func parse(_ time: String) -> (Int, Int)? {
        let parts = time.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        return (hour, minute)
    }

    static func format(hour: Int, minute: Int) -> String {
        String(format: "%02d:%02d", hour, minute)
    }

    static func newID() -> String {
        "preset-\(UUID().uuidString)"
    }
}

@MainActor
@Observable
final class GoStore {
    static let shared = GoStore()

    private(set) var state = GoData.load()

    var presets: [GoPreset] { GoData.ordered(state.presets) }

    var selectedPreset: GoPreset? {
        state.presets.first { $0.id == state.selected }
    }

    /// 一覧に出す名前。同じ名前が続くときは番号を付ける。
    func displayName(of preset: GoPreset) -> String {
        let base = Self.baseName(of: preset)
        let same = presets.filter { Self.baseName(of: $0) == base }
        guard let index = same.firstIndex(where: { $0.id == preset.id }), index > 0 else { return base }
        return "\(base) \(index + 1)"
    }

    private static func baseName(of preset: GoPreset) -> String {
        preset.isTemporary ? "TEMPORARY" : preset.name
    }

    func select(_ id: String) {
        state.selected = id
        persist()
    }

    /// 新しいものは足し（何も選んでいなければ選ぶ）、すでにあれば置き換える。
    func save(_ preset: GoPreset) {
        if let index = state.presets.firstIndex(where: { $0.id == preset.id }) {
            state.presets[index] = preset
        } else {
            state.presets.append(preset)
            if state.selected == nil { state.selected = preset.id }
        }
        persist()
    }

    func delete(_ id: String) {
        state.presets.removeAll { $0.id == id }
        if state.selected == id { state.selected = presets.first?.id }
        persist()
    }

    func expireTemporary() {
        // 変わったときだけ書きこむ（同じ値でも書くと画面が描き直される）
        var next = state
        if GoData.expireTemporary(&next) {
            state = next
            persist()
        }
    }

    private func persist() {
        GoData.save(state)
    }
}
