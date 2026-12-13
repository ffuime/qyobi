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
    /// チェックボックスの印（値はチェック済みかどうか）
    static let mempCheck = NSAttributedString.Key("memp.check")
    /// チェック済みの行の文字（取り消し線と薄い色）
    static let mempDone = NSAttributedString.Key("memp.done")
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
    /// インデント1つぶんの幅
    static let tabWidth: CGFloat = 28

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

    /// 本文の中の行の先頭。チェックボックスは画像（属性つき）なので、属性も見る。
    static func prefix(in s: NSAttributedString, line: NSRange) -> MempLinePrefix {
        let ns = s.string as NSString
        let p = prefix(of: ns.substring(with: line))
        let at = line.location + p.tabs
        guard p.kind == nil, at < NSMaxRange(line), ns.character(at: at) == 0xFFFC,
              let value = s.attribute(.mempCheck, at: at, effectiveRange: nil) else { return p }
        let checked = (value as? Bool) ?? ((value as? NSNumber)?.boolValue ?? false)
        let hasSpace = at + 1 < NSMaxRange(line) && ns.character(at: at + 1) == 32
        return MempLinePrefix(tabs: p.tabs, kind: .check, checked: checked, length: p.tabs + (hasSpace ? 2 : 1))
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
        let done = isOn(attrs, .mempDone)
        let color = MempTextColor(rawValue: attrs[.mempColor] as? String ?? "")?.uiColor ?? UIColor.label
        attrs[.foregroundColor] = done ? UIColor.secondaryLabel : color
        attrs[.backgroundColor] = MempHighlight(rawValue: attrs[.mempHighlight] as? String ?? "")?.uiColor
        attrs[.underlineStyle] = isOn(attrs, .mempUnderline) ? NSUnderlineStyle.single.rawValue : nil
        attrs[.strikethroughStyle] = (isOn(attrs, .mempStrike) || done) ? NSUnderlineStyle.single.rawValue : nil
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
        a[.mempCheck] = nil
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
        // 以前の「☐」「☑」の文字をチェックボックスの画像に置き換える
        let ns = m.string as NSString
        for line in lineRanges(ns).reversed() where line.length > 0 {
            let p = prefix(of: ns.substring(with: line))
            guard p.kind == .check else { continue }
            let at = NSRange(location: line.location + p.tabs, length: 1)
            m.replaceCharacters(in: at, with: checkbox(p.checked, attrs: m.attributes(at: at.location, effectiveRange: nil)))
        }
        m.enumerateAttribute(.attachment, in: NSRange(location: 0, length: m.length)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            if let check = m.attribute(.mempCheck, at: range.location, effectiveRange: nil) {
                let checked = (check as? Bool) ?? ((check as? NSNumber)?.boolValue ?? false)
                attachment.image = checkboxImage(checked)
                attachment.bounds = checkboxBounds(attachment.image)
                return
            }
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
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length)) { value, range, _ in
            if value != nil, s.attribute(.mempCheck, at: range.location, effectiveRange: nil) == nil { count += 1 }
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

    // MARK: チェックボックス

    static func checkboxImage(_ checked: Bool) -> UIImage? {
        let size = UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)
        if checked {
            let colors = UIImage.SymbolConfiguration(paletteColors: [.white, .systemYellow])
            return UIImage(systemName: "checkmark.circle.fill", withConfiguration: size.applying(colors))
        }
        return UIImage(systemName: "circle", withConfiguration: size)?
            .withTintColor(.systemGray2, renderingMode: .alwaysOriginal)
    }

    static func checkboxBounds(_ image: UIImage?) -> CGRect {
        let size = image?.size ?? CGSize(width: 22, height: 22)
        return CGRect(x: 0, y: -4, width: size.width, height: size.height)
    }

    /// チェックボックスの印（画像1文字）
    static func checkbox(_ checked: Bool, attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = checkboxImage(checked)
        attachment.bounds = checkboxBounds(attachment.image)
        let s = NSMutableAttributedString(attachment: attachment)
        var a = cleaned(attrs)
        a[.mempDone] = nil
        a = cleaned(a)
        a[.mempCheck] = checked
        s.addAttributes(a, range: NSRange(location: 0, length: s.length))
        return s
    }

    /// 行の先頭の文字列（タブ・記号）を本文に入れる形にする。「☐」「☑」はチェックボックスの画像になる。
    static func attributedPrefix(_ text: String, attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
        var plain = cleaned(attrs)
        plain[.mempDone] = nil
        plain = cleaned(plain)
        let out = NSMutableAttributedString()
        for ch in text {
            if ch == "☐" || ch == "☑" {
                out.append(checkbox(ch == "☑", attrs: plain))
            } else {
                out.append(NSAttributedString(string: String(ch), attributes: plain))
            }
        }
        return out
    }

    // MARK: 段落（インデントとリストのぶら下げ）

    /// リストの段落の形を整える。
    /// - 番号付きリストは、同じインデントで続く項目ごとに番号の領域を確保する（いちばん長い番号の幅に合わせて広がる）
    /// - 番号はその領域の中で右揃え、本文はいつも同じ位置から始まる
    /// - 折り返した2行目以降も本文の開始位置にそろう
    static func applyParagraphStyles(_ storage: NSTextStorage) {
        let ns = storage.string as NSString
        guard ns.length > 0 else { return }

        struct LineInfo {
            let line: NSRange
            let prefix: MempLinePrefix
            let markerWidth: CGFloat
            let group: Int
        }
        var infos: [LineInfo] = []
        var groupWidth: [Int: CGFloat] = [:]
        var openGroups: [Int: Int] = [:]
        var nextGroup = 0

        for line in lineRanges(ns) {
            let p = prefix(in: storage, line: line)
            var width: CGFloat = 0
            var group = -1
            if let kind = p.kind {
                let marker = NSRange(location: line.location + p.tabs, length: p.length - p.tabs)
                width = ceil(storage.attributedSubstring(from: marker).size().width)
                openGroups = openGroups.filter { $0.key <= p.tabs }
                if kind == .number {
                    if let g = openGroups[p.tabs] {
                        group = g
                    } else {
                        group = nextGroup
                        nextGroup += 1
                        openGroups[p.tabs] = group
                    }
                    groupWidth[group] = max(groupWidth[group] ?? 0, width)
                } else {
                    openGroups[p.tabs] = nil
                }
            } else {
                openGroups = [:]
            }
            infos.append(LineInfo(line: line, prefix: p, markerWidth: width, group: group))
        }

        storage.beginEditing()
        for info in infos {
            let full = ns.paragraphRange(for: NSRange(location: info.line.location, length: 0))
            guard full.length > 0 else { continue }
            let base = CGFloat(info.prefix.tabs) * tabWidth
            var area = info.markerWidth
            var shift: CGFloat = 0
            if info.group >= 0, let widest = groupWidth[info.group] {
                area = widest
                shift = widest - info.markerWidth
            }
            let style = NSMutableParagraphStyle()
            style.defaultTabInterval = tabWidth
            // 番号を右に寄せたぶん、インデントのタブも同じだけずらす
            style.tabStops = (1...8).map { NSTextTab(textAlignment: .natural, location: shift + CGFloat($0) * tabWidth) }
            style.firstLineHeadIndent = shift
            style.headIndent = base + area
            style.paragraphSpacing = 2
            if let current = storage.attribute(.paragraphStyle, at: full.location, effectiveRange: nil) as? NSParagraphStyle,
               current.isEqual(style) {
                continue
            }
            storage.addAttribute(.paragraphStyle, value: style, range: full)
        }
        storage.endEditing()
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
        let p = prefix(in: s, line: range)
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
            if a[.mempCheck] != nil {
                return
            }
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
