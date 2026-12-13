import Foundation

/// 計算式の文字。表示にもそのまま使う。
enum FliculSymbol {
    static let plus: Character = "+"
    static let minus: Character = "−"
    static let times: Character = "×"
    static let divide: Character = "÷"
    static let open: Character = "("
    static let close: Character = ")"
    static let dot: Character = "."

    static let operators: Set<Character> = [plus, minus, times, divide]
}

// MARK: - 計算

/// 計算式を Decimal で計算する。入力途中の式（末尾の演算子、閉じていない括弧）も計算できる。
enum FliculEvaluator {
    enum Failure: Error {
        case syntax
        case divideByZero
    }

    /// 入力途中なら、末尾の演算子や「(」を無視し、閉じていない括弧を補って計算する。
    static func evaluate(_ expression: String) -> Result<Decimal, Failure>? {
        var chars = Array(expression)
        while let last = chars.last,
              FliculSymbol.operators.contains(last) || last == FliculSymbol.open || last == FliculSymbol.dot {
            chars.removeLast()
        }
        guard !chars.isEmpty else { return nil }
        let unclosed = chars.filter { $0 == FliculSymbol.open }.count - chars.filter { $0 == FliculSymbol.close }.count
        if unclosed > 0 {
            chars += Array(repeating: FliculSymbol.close, count: unclosed)
        }

        var parser = Parser(chars: chars)
        do {
            let value = try parser.parseExpression()
            guard parser.isAtEnd else { return .failure(.syntax) }
            return .success(value)
        } catch let failure as Failure {
            return .failure(failure)
        } catch {
            return .failure(.syntax)
        }
    }

    private struct Parser {
        let chars: [Character]
        var index = 0

        var isAtEnd: Bool { index >= chars.count }
        private var current: Character? { isAtEnd ? nil : chars[index] }

        mutating func parseExpression() throws -> Decimal {
            var value = try parseTerm()
            while let op = current, op == FliculSymbol.plus || op == FliculSymbol.minus {
                index += 1
                let rhs = try parseTerm()
                value = op == FliculSymbol.plus ? value + rhs : value - rhs
            }
            return value
        }

        mutating func parseTerm() throws -> Decimal {
            var value = try parseFactor()
            while let op = current, op == FliculSymbol.times || op == FliculSymbol.divide {
                index += 1
                let rhs = try parseFactor()
                if op == FliculSymbol.times {
                    value *= rhs
                } else {
                    guard rhs != 0 else { throw Failure.divideByZero }
                    value /= rhs
                }
            }
            return value
        }

        mutating func parseFactor() throws -> Decimal {
            guard let c = current else { throw Failure.syntax }
            if c == FliculSymbol.minus {
                index += 1
                return -(try parseFactor())
            }
            if c == FliculSymbol.plus {
                index += 1
                return try parseFactor()
            }
            if c == FliculSymbol.open {
                index += 1
                let value = try parseExpression()
                guard current == FliculSymbol.close else { throw Failure.syntax }
                index += 1
                return value
            }
            var number = ""
            while let d = current, d.isNumber || d == FliculSymbol.dot {
                number.append(d)
                index += 1
            }
            guard !number.isEmpty,
                  let value = Decimal(string: number, locale: Locale(identifier: "en_US_POSIX")) else {
                throw Failure.syntax
            }
            return value
        }
    }

    static func format(_ value: Decimal) -> String {
        let number = NSDecimalNumber(decimal: value)
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        if abs(number.doubleValue) >= 1e16 {
            formatter.numberStyle = .scientific
            formatter.maximumSignificantDigits = 10
        } else {
            formatter.numberStyle = .decimal
            formatter.maximumFractionDigits = 10
        }
        return formatter.string(from: number) ?? "\(value)"
    }
}

// MARK: - 履歴

struct FliculHistoryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    let expression: String
    let result: String
    var date = Date()
}

enum FliculStorage {
    static let expressionKey = "flicul.expression"
    static let historyKey = "flicul.history"
    static let historyLimit = 200

    static func decodeHistory(_ data: Data?) -> [FliculHistoryEntry] {
        guard let data, let entries = try? JSONDecoder().decode([FliculHistoryEntry].self, from: data) else { return [] }
        return entries
    }
}

// MARK: - 入力と状態

final class FliculModel: ObservableObject {
    @Published private(set) var expression: String {
        didSet { defaults.set(expression, forKey: FliculStorage.expressionKey) }
    }
    @Published private(set) var history: [FliculHistoryEntry] {
        didSet {
            if let data = try? JSONEncoder().encode(history) {
                defaults.set(data, forKey: FliculStorage.historyKey)
            }
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        expression = defaults.string(forKey: FliculStorage.expressionKey) ?? ""
        history = FliculStorage.decodeHistory(defaults.data(forKey: FliculStorage.historyKey))
    }

    /// 大きく表示する結果。式が空なら0、計算できなければ「エラー」。
    var resultText: String {
        guard let result = FliculEvaluator.evaluate(expression) else { return "0" }
        switch result {
        case .success(let value): return FliculEvaluator.format(value)
        case .failure: return "エラー"
        }
    }

    private var hasOperation: Bool {
        expression.dropFirst().contains { FliculSymbol.operators.contains($0) }
            || expression.contains(FliculSymbol.open)
    }

    /// いま入力中の数（末尾の数字と小数点のかたまり）。
    private var currentNumber: Substring {
        expression.reversed().prefix { $0.isNumber || $0 == FliculSymbol.dot }.reversed().reduce(into: Substring()) { $0.append($1) }
    }

    func input(_ key: String) {
        guard let symbol = key.first else { return }
        var e = expression
        let last = e.last

        if symbol.isNumber {
            if last == FliculSymbol.close { e.append(FliculSymbol.times) }
            if currentNumber == "0" { e.removeLast() }
            e.append(symbol)
        } else if symbol == FliculSymbol.dot {
            if last == FliculSymbol.close { e.append(FliculSymbol.times) }
            let number = currentNumber
            guard !number.contains(FliculSymbol.dot) else { return }
            if number.isEmpty { e.append("0") }
            e.append(FliculSymbol.dot)
        } else if symbol == FliculSymbol.minus {
            if last == FliculSymbol.minus { return }
            if last == FliculSymbol.plus || last == FliculSymbol.dot { e.removeLast() }
            e.append(FliculSymbol.minus)
        } else if FliculSymbol.operators.contains(symbol) {
            while let l = e.last, FliculSymbol.operators.contains(l) || l == FliculSymbol.dot { e.removeLast() }
            guard let l = e.last, l != FliculSymbol.open else { return }
            e.append(symbol)
        } else if symbol == FliculSymbol.open {
            if let l = last, l.isNumber || l == FliculSymbol.close || l == FliculSymbol.dot {
                e.append(FliculSymbol.times)
            }
            e.append(FliculSymbol.open)
        } else if symbol == FliculSymbol.close {
            let unclosed = e.filter { $0 == FliculSymbol.open }.count - e.filter { $0 == FliculSymbol.close }.count
            guard unclosed > 0, let l = last, l.isNumber || l == FliculSymbol.close else { return }
            e.append(FliculSymbol.close)
        }
        expression = e
    }

    func backspace() {
        guard !expression.isEmpty else { return }
        expression.removeLast()
    }

    /// 結果を消す。計算になっていれば履歴に残す。
    func clear() {
        if hasOperation, case .success(let value)? = FliculEvaluator.evaluate(expression) {
            let entry = FliculHistoryEntry(expression: expression, result: FliculEvaluator.format(value))
            history = Array(([entry] + history).prefix(FliculStorage.historyLimit))
        }
        expression = ""
    }

    func restore(_ entry: FliculHistoryEntry) {
        expression = entry.expression
    }

    func clearHistory() {
        history = []
    }
}
