import UIKit
import UniformTypeIdentifiers

// 本文の書式は「意味」の属性（memp.*）で持ち、フォントや色はそこから作り直す。
// 保存した本文を開くたびに作り直すので、ダークモードでも色が正しく出る。

extension NSAttributedString.Key {
    static let mempStyle = NSAttributedString.Key("memp.style")
    static let mempBold = NSAttributedString.Key("memp.bold")
    static let mempItalic = NSAttributedString.Key("memp.italic")
    static let mempUnderline = NSAttributedString.Key("memp.underline")
    static let mempStrike = NSAttributedString.Key("memp.strike")
    static let mempColor = NSAttributedString.Key("memp.color")
    static let mempHighlight = NSAttributedString.Key("memp.highlight")
    /// 添付ファイルの保存名
    static let mempFile = NSAttributedString.Key("memp.file")
}

enum MempTextStyle: String, CaseIterable, Identifiable {
    case title, heading, subheading, body, mono

    var id: String { rawValue }

    var label: String {
        switch self {
        case .title: return "タイトル"
        case .heading: return "見出し"
        case .subheading: return "小見出し"
        case .body: return "本文"
        case .mono: return "等幅"
        }
    }

    var size: CGFloat {
        switch self {
        case .title: return 28
        case .heading: return 22
        case .subheading: return 19
        case .body: return 17
        case .mono: return 16
        }
    }

    var weight: UIFont.Weight {
        switch self {
        case .title, .heading: return .bold
        case .subheading: return .semibold
        case .body, .mono: return .regular
        }
    }
}

enum MempTextColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, purple, gray

    var id: String { rawValue }

    var uiColor: UIColor {
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }
}

enum MempHighlight: String, CaseIterable, Identifiable {
    case yellow, green, blue, pink, purple

    var id: String { rawValue }

    var uiColor: UIColor {
        switch self {
        case .yellow: return UIColor.systemYellow.withAlphaComponent(0.35)
        case .green: return UIColor.systemGreen.withAlphaComponent(0.3)
        case .blue: return UIColor.systemBlue.withAlphaComponent(0.25)
        case .pink: return UIColor.systemPink.withAlphaComponent(0.3)
        case .purple: return UIColor.systemPurple.withAlphaComponent(0.3)
        }
    }
}

enum MempListKind: String, CaseIterable, Identifiable {
    case bullet, dash, number, check

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bullet: return "箇条書き"
        case .dash: return "ダッシュ付き"
        case .number: return "番号付き"
        case .check: return "チェックボックス"
        }
    }

    var symbol: String {
        switch self {
        case .bullet: return "list.bullet"
        case .dash: return "list.dash"
        case .number: return "list.number"
        case .check: return "checklist"
        }
    }

    func marker(_ number: Int) -> String {
        switch self {
        case .bullet: return "• "
        case .dash: return "– "
        case .number: return "\(number). "
        case .check: return "☐ "
        }
    }
}

/// 行の先頭：インデント（タブ）とリストの記号
struct MempLinePrefix {
    var tabs: Int
    var kind: MempListKind?
    var number = 0
    var checked = false
    /// タブと記号を合わせた長さ（UTF-16）
    var length: Int
}

enum MempText {
    static let maxImageWidth: CGFloat = 320

    // MARK: 行の先頭

    static func prefix(of line: String) -> MempLinePrefix {
        let ns = line as NSString
        var i = 0
        while i < ns.length && ns.character(at: i) == 9 { i += 1 }
        let rest = ns.substring(from: i)
        if rest.hasPrefix("• ") { return MempLinePrefix(tabs: i, kind: .bullet, length: i + 2) }
        if rest.hasPrefix("– ") { return MempLinePrefix(tabs: i, kind: .dash, length: i + 2) }
        if rest.hasPrefix("☐ ") { return MempLinePrefix(tabs: i, kind: .check, length: i + 2) }
        if rest.hasPrefix("☑ ") { return MempLinePrefix(tabs: i, kind: .check, checked: true, length: i + 2) }
        if let match = rest.range(of: #"^\d{1,4}\. "#, options: .regularExpression) {
            let marker = String(rest[match])
            let number = Int(marker.dropLast(2)) ?? 1
            return MempLinePrefix(tabs: i, kind: .number, number: number, length: i + (marker as NSString).length)
        }
        return MempLinePrefix(tabs: i, kind: nil, length: i)
    }

    static func stripPrefix(_ line: String) -> String {
        let p = prefix(of: line)
        return (line as NSString).substring(from: p.length)
    }

    static func markerString(_ p: MempLinePrefix) -> String {
        guard let kind = p.kind else { return "" }
        switch kind {
        case .number: return "\(p.number). "
        case .check: return p.checked ? "☑ " : "☐ "
        default: return kind.marker(0)
        }
    }

    /// 改行で区切った行の範囲（最後が改行で終わるときは空の行を足さない）
    static func lineRanges(_ s: NSString) -> [NSRange] {
        var result: [NSRange] = []
        var start = 0
        while true {
            let r = s.range(of: "\n", options: [], range: NSRange(location: start, length: s.length - start))
            if r.location == NSNotFound {
                result.append(NSRange(location: start, length: s.length - start))
                break
            }
            result.append(NSRange(location: start, length: r.location - start))
            start = r.location + 1
            if start >= s.length { break }
        }
        return result
    }

    // MARK: 書式

    static func isOn(_ attrs: [NSAttributedString.Key: Any], _ key: NSAttributedString.Key) -> Bool {
        if let b = attrs[key] as? Bool { return b }
        if let n = attrs[key] as? NSNumber { return n.boolValue }
        return false
    }

    static func font(style: MempTextStyle, bold: Bool, italic: Bool) -> UIFont {
        var font: UIFont
        if style == .mono {
            font = .monospacedSystemFont(ofSize: style.size, weight: bold ? .bold : .regular)
        } else {
            let weight: UIFont.Weight = bold ? (style.weight == .regular ? .bold : .heavy) : style.weight
            font = .systemFont(ofSize: style.size, weight: weight)
        }
        if italic {
            let traits = font.fontDescriptor.symbolicTraits.union(.traitItalic)
            if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
                font = UIFont(descriptor: descriptor, size: style.size)
            }
        }
        return font
    }

    /// 意味の属性から、表示用のフォントや色を作る。
    static func render(_ attrs: inout [NSAttributedString.Key: Any]) {
        let style = MempTextStyle(rawValue: attrs[.mempStyle] as? String ?? "") ?? .body
        attrs[.font] = font(style: style, bold: isOn(attrs, .mempBold), italic: isOn(attrs, .mempItalic))
        attrs[.foregroundColor] = MempTextColor(rawValue: attrs[.mempColor] as? String ?? "")?.uiColor ?? UIColor.label
        attrs[.backgroundColor] = MempHighlight(rawValue: attrs[.mempHighlight] as? String ?? "")?.uiColor
        attrs[.underlineStyle] = isOn(attrs, .mempUnderline) ? NSUnderlineStyle.single.rawValue : nil
        attrs[.strikethroughStyle] = isOn(attrs, .mempStrike) ? NSUnderlineStyle.single.rawValue : nil
    }

    static func restyle(_ s: NSMutableAttributedString, range: NSRange? = nil) {
        let r = range ?? NSRange(location: 0, length: s.length)
        guard r.length > 0 else { return }
        var runs: [(NSRange, [NSAttributedString.Key: Any])] = []
        s.enumerateAttributes(in: r) { attrs, sub, _ in
            var a = attrs
            render(&a)
            runs.append((sub, a))
        }
        for (sub, a) in runs {
            s.setAttributes(a, range: sub)
        }
    }

    static var typingDefaults: [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [.mempStyle: MempTextStyle.body.rawValue]
        render(&a)
        return a
    }

    /// 文字を足すときの属性（リンクや画像は引き継がない）
    static func cleaned(_ attrs: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var a = attrs
        a[.link] = nil
        a[.attachment] = nil
        a[.mempFile] = nil
        if a[.mempStyle] == nil { a[.mempStyle] = MempTextStyle.body.rawValue }
        render(&a)
        return a
    }

    // MARK: 保存

    static func archive(_ s: NSAttributedString) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: s, requiringSecureCoding: false)
    }

    static func unarchive(_ data: Data) -> NSAttributedString? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = false
        defer { unarchiver.finishDecoding() }
        return unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSAttributedString
    }

    /// 開いた本文の表示を整える（フォント・色・画像の大きさ）。
    static func prepare(_ s: NSAttributedString) -> NSMutableAttributedString {
        let m = NSMutableAttributedString(attributedString: s)
        restyle(m)
        m.enumerateAttribute(.attachment, in: NSRange(location: 0, length: m.length)) { value, _, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            if attachment.image == nil, let data = attachment.contents, let image = UIImage(data: data) {
                attachment.image = image
            }
            if let image = attachment.image {
                attachment.bounds = fittedBounds(image.size)
            }
        }
        return m
    }

    static func plainText(_ s: NSAttributedString) -> String {
        s.string.replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    static func imageCount(_ s: NSAttributedString) -> Int {
        var count = 0
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length)) { value, _, _ in
            if value != nil { count += 1 }
        }
        return count
    }

    // MARK: 画像

    static func fittedBounds(_ size: CGSize) -> CGRect {
        guard size.width > 0 else { return .zero }
        let width = min(size.width, maxImageWidth)
        return CGRect(x: 0, y: 0, width: width, height: size.height * width / size.width)
    }

    static func imageAttachment(_ image: UIImage) -> NSTextAttachment {
        let scaled = downscale(image, limit: 1600)
        let data = scaled.jpegData(compressionQuality: 0.8) ?? Data()
        let attachment = NSTextAttachment(data: data, ofType: UTType.jpeg.identifier)
        attachment.image = scaled
        attachment.bounds = fittedBounds(scaled.size)
        return attachment
    }

    private static func downscale(_ image: UIImage, limit: CGFloat) -> UIImage {
        let longest = Swift.max(image.size.width, image.size.height)
        guard longest > limit else { return image }
        let scale = limit / longest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    // MARK: 自動リンク

    private static let detector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
    )

    /// URL・メールアドレス・電話番号にリンクを付け直す（添付ファイルのリンクは残す）。
    static func applyLinks(_ storage: NSTextStorage) {
        let full = NSRange(location: 0, length: storage.length)
        guard full.length > 0 else { return }
        storage.beginEditing()
        var stale: [NSRange] = []
        storage.enumerateAttribute(.link, in: full) { value, range, _ in
            guard value != nil else { return }
            if storage.attribute(.mempFile, at: range.location, effectiveRange: nil) == nil {
                stale.append(range)
            }
        }
        for range in stale { storage.removeAttribute(.link, range: range) }
        detector?.enumerateMatches(in: storage.string, options: [], range: full) { result, _, _ in
            guard let result else { return }
            var url = result.url
            if result.resultType == .phoneNumber, let number = result.phoneNumber {
                url = URL(string: "tel:" + number.filter { "0123456789+".contains($0) })
            }
            if let url, storage.attribute(.mempFile, at: result.range.location, effectiveRange: nil) == nil {
                storage.addAttribute(.link, value: url, range: result.range)
            }
        }
        storage.endEditing()
    }

    // MARK: Markdown

    /// インデント・リスト・見出し・装飾・リンクを含めてMarkdownにする。
    static func markdown(_ s: NSAttributedString) -> String {
        let ns = s.string as NSString
        guard ns.length > 0 else { return "" }
        return lineRanges(ns).map { markdownLine(s, $0) }.joined(separator: "\n")
    }

    private static func markdownLine(_ s: NSAttributedString, _ range: NSRange) -> String {
        let ns = s.string as NSString
        let line = ns.substring(with: range)
        let p = prefix(of: line)
        let content = NSRange(location: range.location + p.length, length: range.length - p.length)
        var head = ""
        if let kind = p.kind {
            head = String(repeating: "    ", count: p.tabs)
            switch kind {
            case .bullet: head += "* "
            case .dash: head += "- "
            case .number: head += "\(p.number). "
            case .check: head += p.checked ? "- [x] " : "- [ ] "
            }
        } else {
            head = String(repeating: "&emsp;", count: p.tabs)
            if content.length > 0, let style = s.attribute(.mempStyle, at: content.location, effectiveRange: nil) as? String {
                switch style {
                case MempTextStyle.title.rawValue: head = "# " + head
                case MempTextStyle.heading.rawValue: head = "## " + head
                case MempTextStyle.subheading.rawValue: head = "### " + head
                default: break
                }
            }
        }
        return head + markdownInline(s, content)
    }

    private static func markdownInline(_ s: NSAttributedString, _ range: NSRange) -> String {
        guard range.length > 0 else { return "" }
        let ns = s.string as NSString
        var result = ""
        s.enumerateAttributes(in: range) { a, r, _ in
            let text = ns.substring(with: r)
            if a[.attachment] != nil {
                result += text.replacingOccurrences(of: "\u{FFFC}", with: "[画像]")
                return
            }
            if a[.mempFile] != nil {
                result += text
                return
            }
            let core = text.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty, let coreRange = text.range(of: core) else {
                result += text
                return
            }
            var m = core
            let isHeading = [MempTextStyle.title.rawValue, MempTextStyle.heading.rawValue, MempTextStyle.subheading.rawValue]
                .contains(a[.mempStyle] as? String ?? "")
            if (a[.mempStyle] as? String) == MempTextStyle.mono.rawValue {
                m = "`\(m)`"
            } else {
                if isOn(a, .mempBold) && !isHeading { m = "**\(m)**" }
                if isOn(a, .mempItalic) { m = "*\(m)*" }
            }
            if isOn(a, .mempStrike) { m = "~~\(m)~~" }
            if isOn(a, .mempUnderline) { m = "<u>\(m)</u>" }
            if let url = a[.link] as? URL, ["http", "https"].contains(url.scheme ?? ""), url.absoluteString != core {
                m = "[\(m)](\(url.absoluteString))"
            }
            result += String(text[..<coreRange.lowerBound]) + m + String(text[coreRange.upperBound...])
        }
        return result
    }
}
