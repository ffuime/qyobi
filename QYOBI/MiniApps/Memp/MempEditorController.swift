import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// メモ入力欄（UITextView）の操作をまとめる。書式・インデント・行の移動・リスト・添付・取り消し・保存。
/// 文字を書き換える操作はすべて `replace` を通し、取り消し／やり直しができるようにする。
final class MempEditorController: NSObject, ObservableObject, UITextViewDelegate, UIGestureRecognizerDelegate {
    let noteID: UUID
    private let store = MempStore.shared
    private(set) weak var textView: UITextView?
    private var toolkitHost: UIHostingController<MempToolkit>?

    @Published var canUndo = false
    @Published var canRedo = false
    @Published var showFormat = false
    @Published var showProperties = false
    @Published var showPhotos = false
    @Published var showCamera = false
    @Published var showScanner = false
    @Published var showFiles = false
    @Published var previewURL: URL?
    /// インデントボタンを押したときの向き（最後に選んだほう）。1 = 右、-1 = 左
    @Published var lastIndent = 1
    /// 上下移動ボタンを押したときの向き。-1 = 上、1 = 下
    @Published var lastMove = -1
    /// 書式シートの表示を更新するための番号
    @Published private(set) var formatRevision = 0

    private var dirty = false
    private var deleted = false
    private var saveTimer: Timer?
    private var linkTimer: Timer?

    init(noteID: UUID) {
        self.noteID = noteID
        super.init()
        let center = NotificationCenter.default
        for name in [Notification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            center.addObserver(self, selector: #selector(undoChanged), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(appWillResign), name: UIApplication.willResignActiveNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        saveTimer?.invalidate()
        linkTimer?.invalidate()
    }

    // MARK: - 入力欄を作る

    func makeTextView() -> UITextView {
        let tv = UITextView()
        tv.backgroundColor = .clear
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 14, bottom: 40, right: 14)
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.isFindInteractionEnabled = true
        tv.linkTextAttributes = [
            .foregroundColor: UIColor.link,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]

        let body = store.loadBody(noteID).map(MempText.prepare) ?? NSMutableAttributedString()
        tv.attributedText = body
        tv.typingAttributes = MempText.typingDefaults
        MempText.applyLinks(tv.textStorage)
        tv.delegate = self

        // チェックボックスとリンクのタップ
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        tv.addGestureRecognizer(tap)

        // キーボードの上のツールキット
        let host = UIHostingController(rootView: MempToolkit(controller: self))
        host.view.backgroundColor = .clear
        host.view.frame = CGRect(x: 0, y: 0, width: 400, height: 60)
        host.view.autoresizingMask = .flexibleWidth
        tv.inputAccessoryView = host.view
        toolkitHost = host

        textView = tv

        // 新しいメモはすぐ書き始める
        if body.length == 0 {
            DispatchQueue.main.async { tv.becomeFirstResponder() }
        }
        return tv
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    // MARK: - 保存

    /// 画面を離れるとき。空のメモは残さない。
    func finish() {
        save()
        let presenting = showCamera || showScanner || showFiles || showPhotos || showFormat || showProperties
        guard !presenting else { return }
        detach()
        guard !deleted, let note = store.note(noteID) else { return }
        if note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && note.attachmentCount == 0 {
            store.delete([noteID])
        }
    }

    func markDeleted() {
        deleted = true
        saveTimer?.invalidate()
    }

    func save() {
        saveTimer?.invalidate()
        guard dirty, !deleted, let tv = textView else { return }
        dirty = false
        store.saveBody(noteID, tv.attributedText)
    }

    @objc private func appWillResign() {
        save()
    }

    private func textChanged() {
        dirty = true
        DispatchQueue.main.async { self.updateUndo() }
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            self?.save()
        }
        scheduleLinks()
    }

    private func scheduleLinks() {
        linkTimer?.invalidate()
        linkTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self, let tv = self.textView else { return }
            // 日本語の変換中はさわらない
            guard tv.markedTextRange == nil else {
                self.scheduleLinks()
                return
            }
            let typing = tv.typingAttributes
            MempText.applyLinks(tv.textStorage)
            tv.typingAttributes = MempText.cleaned(typing)
        }
    }

    // MARK: - 取り消し

    @objc private func undoChanged(_ note: Notification) {
        DispatchQueue.main.async { self.updateUndo() }
    }

    func updateUndo() {
        let manager = textView?.undoManager
        let undo = manager?.canUndo ?? false
        let redo = manager?.canRedo ?? false
        if undo != canUndo { canUndo = undo }
        if redo != canRedo { canRedo = redo }
    }

    func undo() {
        textView?.undoManager?.undo()
        textChanged()
    }

    func redo() {
        textView?.undoManager?.redo()
        textChanged()
    }

    /// 範囲を置き換える。取り消すと元に戻る。
    func replace(_ range: NSRange, with new: NSAttributedString, select: NSRange? = nil) {
        guard let tv = textView else { return }
        let storage = tv.textStorage
        guard NSMaxRange(range) <= storage.length else { return }
        let old = storage.attributedSubstring(from: range)
        let oldSelection = tv.selectedRange
        let newRange = NSRange(location: range.location, length: new.length)
        tv.undoManager?.registerUndo(withTarget: self) { target in
            target.replace(newRange, with: old, select: oldSelection)
        }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: new)
        storage.endEditing()
        if let select, NSMaxRange(select) <= storage.length {
            tv.selectedRange = select
        }
        tv.scrollRangeToVisible(tv.selectedRange)
        textChanged()
    }

    // MARK: - UITextViewDelegate

    func textViewDidChange(_ textView: UITextView) {
        textChanged()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        if textView.typingAttributes[.link] != nil || textView.typingAttributes[.mempFile] != nil {
            textView.typingAttributes = MempText.cleaned(textView.typingAttributes)
        }
        if showFormat { formatRevision += 1 }
    }

    /// 改行したとき：リストは次の項目を作り、空の項目ならリストを終える。インデントは引き継ぐ。見出しの次は本文に戻す。
    func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", range.length == 0, tv.markedTextRange == nil else { return true }
        let ns = tv.textStorage.string as NSString
        let line = ns.paragraphRange(for: NSRange(location: range.location, length: 0))
        var lineText = ns.substring(with: line)
        if lineText.hasSuffix("\n") { lineText.removeLast() }
        let p = MempText.prefix(of: lineText)
        let style = tv.typingAttributes[.mempStyle] as? String ?? MempTextStyle.body.rawValue
        let isHeading = style != MempTextStyle.body.rawValue && style != MempTextStyle.mono.rawValue
        guard p.kind != nil || p.tabs > 0 || isHeading else { return true }

        var attrs = MempText.cleaned(tv.typingAttributes)
        if isHeading {
            attrs[.mempStyle] = MempTextStyle.body.rawValue
            attrs = MempText.cleaned(attrs)
        }

        if p.kind != nil && (lineText as NSString).length == p.length && range.location == line.location + p.length {
            replace(
                NSRange(location: line.location, length: p.length),
                with: NSAttributedString(string: String(repeating: "\t", count: p.tabs), attributes: attrs),
                select: NSRange(location: line.location + p.tabs, length: 0)
            )
            tv.typingAttributes = attrs
            return false
        }

        var next = String(repeating: "\t", count: p.tabs)
        if let kind = p.kind {
            next += kind == .number ? "\(p.number + 1). " : kind.marker(0)
        }
        let insert = NSAttributedString(string: "\n" + next, attributes: attrs)
        replace(range, with: insert, select: NSRange(location: range.location + insert.length, length: 0))
        tv.typingAttributes = attrs
        return false
    }

    // MARK: - タップ（チェックボックス・リンク）

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let tv = textView, g.state == .ended else { return }
        let point = g.location(in: tv)
        guard let position = tv.closestPosition(to: point) else { return }
        let index = tv.offset(from: tv.beginningOfDocument, to: position)
        let storage = tv.textStorage
        for i in [index, index - 1] where i >= 0 && i < storage.length {
            guard let start = tv.position(from: tv.beginningOfDocument, offset: i),
                  let end = tv.position(from: start, offset: 1),
                  let range = tv.textRange(from: start, to: end),
                  tv.firstRect(for: range).insetBy(dx: -8, dy: -6).contains(point) else { continue }
            let ch = (storage.string as NSString).character(at: i)
            if ch == 0x2610 || ch == 0x2611 {
                toggleCheck(at: i)
                return
            }
            if let file = storage.attribute(.mempFile, at: i, effectiveRange: nil) as? String {
                previewURL = store.filesURL.appendingPathComponent(file)
                return
            }
            if let url = storage.attribute(.link, at: i, effectiveRange: nil) as? URL {
                UIApplication.shared.open(url)
                return
            }
        }
    }

    private func toggleCheck(at index: Int) {
        guard let tv = textView else { return }
        let storage = tv.textStorage
        let checked = (storage.string as NSString).character(at: index) == 0x2611
        let attrs = storage.attributes(at: index, effectiveRange: nil)
        replace(
            NSRange(location: index, length: 1),
            with: NSAttributedString(string: checked ? "☐" : "☑", attributes: attrs),
            select: tv.selectedRange
        )
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - 行の操作

    private var selection: NSRange { textView?.selectedRange ?? NSRange(location: 0, length: 0) }

    /// 選択中の段落の範囲と、その中の各行（改行を除く）
    private func selectedLines() -> (block: NSRange, lines: [NSRange], text: NSString)? {
        guard let tv = textView else { return nil }
        let ns = tv.textStorage.string as NSString
        let block = ns.paragraphRange(for: tv.selectedRange)
        let text = ns.substring(with: block) as NSString
        return (block, MempText.lineRanges(text), text)
    }

    /// 選択中の各行の先頭（インデントとリストの記号）を書き換える。nilを返した行はそのまま。
    private func rewritePrefixes(_ make: (_ index: Int, _ prefix: MempLinePrefix) -> String?) {
        guard let tv = textView, let selected = selectedLines() else { return }
        let (block, lines, text) = (selected.block, selected.lines, selected.text)
        let sel = tv.selectedRange
        let newBlock = NSMutableAttributedString(attributedString: tv.textStorage.attributedSubstring(from: block))
        var changed = false
        var caretDelta = 0
        for (i, line) in lines.enumerated().reversed() {
            let p = MempText.prefix(of: text.substring(with: line))
            guard let newPrefix = make(i, p) else { continue }
            let attrs: [NSAttributedString.Key: Any]
            if line.length > 0 {
                attrs = MempText.cleaned(newBlock.attributes(at: line.location, effectiveRange: nil))
            } else {
                attrs = MempText.cleaned(tv.typingAttributes)
            }
            newBlock.replaceCharacters(
                in: NSRange(location: line.location, length: p.length),
                with: NSAttributedString(string: newPrefix, attributes: attrs)
            )
            changed = true
            if i == 0 { caretDelta = (newPrefix as NSString).length - p.length }
        }
        guard changed else { return }
        let newSelection: NSRange
        if sel.length == 0 && lines.count == 1 {
            newSelection = NSRange(location: max(block.location, sel.location + caretDelta), length: 0)
        } else {
            var length = newBlock.length
            if newBlock.string.hasSuffix("\n") { length -= 1 }
            newSelection = NSRange(location: block.location, length: max(0, length))
        }
        replace(block, with: newBlock, select: newSelection)
    }

    /// 1つぶんインデントする（1 = 右、-1 = 左）
    func indent(_ delta: Int) {
        lastIndent = delta
        rewritePrefixes { _, p in
            let tabs = max(0, min(8, p.tabs + delta))
            guard tabs != p.tabs else { return nil }
            return String(repeating: "\t", count: tabs) + MempText.markerString(p)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// リストにする。選んだ行がすべて同じリストなら外す。
    func setList(_ kind: MempListKind) {
        guard let selected = selectedLines() else { return }
        let all = selected.lines.allSatisfy { MempText.prefix(of: selected.text.substring(with: $0)).kind == kind }
        rewritePrefixes { i, p in
            let tabs = String(repeating: "\t", count: p.tabs)
            return all ? tabs : tabs + kind.marker(i + 1)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// 今の行（選んだ行）を1つぶん上（-1）か下（1）へ動かす。
    func moveLine(_ delta: Int) {
        lastMove = delta
        guard let tv = textView else { return }
        let storage = tv.textStorage
        let ns = storage.string as NSString
        let sel = tv.selectedRange
        let block = ns.paragraphRange(for: sel)
        guard block.length > 0 else { return }

        if delta < 0 {
            guard block.location > 0 else { return }
            let prev = ns.paragraphRange(for: NSRange(location: block.location - 1, length: 0))
            let upper = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: prev))
            let lower = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: block))
            if !lower.string.hasSuffix("\n") {
                let newline = upper.attributedSubstring(from: NSRange(location: upper.length - 1, length: 1))
                lower.append(newline)
                upper.deleteCharacters(in: NSRange(location: upper.length - 1, length: 1))
            }
            let result = NSMutableAttributedString(attributedString: lower)
            result.append(upper)
            replace(
                NSRange(location: prev.location, length: prev.length + block.length),
                with: result,
                select: NSRange(location: sel.location - prev.length, length: sel.length)
            )
        } else {
            let end = NSMaxRange(block)
            guard end < ns.length else { return }
            let next = ns.paragraphRange(for: NSRange(location: end, length: 0))
            let upper = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: block))
            let lower = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: next))
            if !lower.string.hasSuffix("\n") {
                let newline = upper.attributedSubstring(from: NSRange(location: upper.length - 1, length: 1))
                lower.append(newline)
                upper.deleteCharacters(in: NSRange(location: upper.length - 1, length: 1))
            }
            let result = NSMutableAttributedString(attributedString: lower)
            result.append(upper)
            replace(
                NSRange(location: block.location, length: block.length + next.length),
                with: result,
                select: NSRange(location: sel.location + lower.length, length: sel.length)
            )
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - 書式

    var currentAttributes: [NSAttributedString.Key: Any] {
        guard let tv = textView else { return MempText.typingDefaults }
        let sel = tv.selectedRange
        if sel.length > 0, sel.location < tv.textStorage.length {
            return tv.textStorage.attributes(at: sel.location, effectiveRange: nil)
        }
        return tv.typingAttributes
    }

    var currentStyle: MempTextStyle {
        MempTextStyle(rawValue: currentAttributes[.mempStyle] as? String ?? "") ?? .body
    }

    var currentColor: MempTextColor? {
        MempTextColor(rawValue: currentAttributes[.mempColor] as? String ?? "")
    }

    var currentHighlight: MempHighlight? {
        MempHighlight(rawValue: currentAttributes[.mempHighlight] as? String ?? "")
    }

    func isOn(_ key: NSAttributedString.Key) -> Bool {
        MempText.isOn(currentAttributes, key)
    }

    /// タイトル・見出しなどは段落ごと
    func applyStyle(_ style: MempTextStyle) {
        guard let tv = textView else { return }
        let sel = tv.selectedRange
        let block = (tv.textStorage.string as NSString).paragraphRange(for: sel)
        if block.length > 0 {
            let m = NSMutableAttributedString(attributedString: tv.textStorage.attributedSubstring(from: block))
            m.addAttribute(.mempStyle, value: style.rawValue, range: NSRange(location: 0, length: m.length))
            MempText.restyle(m)
            replace(block, with: m, select: sel)
        }
        var typing = tv.typingAttributes
        typing[.mempStyle] = style.rawValue
        tv.typingAttributes = MempText.cleaned(typing)
        formatRevision += 1
    }

    /// 太字・斜体・下線・取り消し線。選択がなければこれから入力する文字に。
    func toggle(_ key: NSAttributedString.Key) {
        guard let tv = textView else { return }
        let sel = tv.selectedRange
        if sel.length == 0 {
            var typing = tv.typingAttributes
            typing[key] = !MempText.isOn(typing, key)
            tv.typingAttributes = MempText.cleaned(typing)
        } else {
            let m = NSMutableAttributedString(attributedString: tv.textStorage.attributedSubstring(from: sel))
            let full = NSRange(location: 0, length: m.length)
            var allOn = true
            m.enumerateAttributes(in: full) { attrs, _, stop in
                if !MempText.isOn(attrs, key) {
                    allOn = false
                    stop.pointee = true
                }
            }
            m.addAttribute(key, value: !allOn, range: full)
            MempText.restyle(m)
            replace(sel, with: m, select: sel)
        }
        formatRevision += 1
    }

    /// 文字色・ハイライト。nilで元に戻す。
    func setValue(_ key: NSAttributedString.Key, _ value: String?) {
        guard let tv = textView else { return }
        let sel = tv.selectedRange
        if sel.length == 0 {
            var typing = tv.typingAttributes
            typing[key] = value
            tv.typingAttributes = MempText.cleaned(typing)
        } else {
            let m = NSMutableAttributedString(attributedString: tv.textStorage.attributedSubstring(from: sel))
            let full = NSRange(location: 0, length: m.length)
            if let value {
                m.addAttribute(key, value: value, range: full)
            } else {
                m.removeAttribute(key, range: full)
            }
            MempText.restyle(m)
            replace(sel, with: m, select: sel)
        }
        formatRevision += 1
    }

    // MARK: - 添付

    func insertImages(_ images: [UIImage]) {
        guard let tv = textView, !images.isEmpty else { return }
        let sel = tv.selectedRange
        let ns = tv.textStorage.string as NSString
        let attrs = MempText.cleaned(tv.typingAttributes)
        let s = NSMutableAttributedString()
        if sel.location > 0 && ns.character(at: sel.location - 1) != 10 {
            s.append(NSAttributedString(string: "\n", attributes: attrs))
        }
        for image in images {
            let piece = NSMutableAttributedString(attachment: MempText.imageAttachment(image))
            piece.addAttributes(attrs, range: NSRange(location: 0, length: piece.length))
            s.append(piece)
            s.append(NSAttributedString(string: "\n", attributes: attrs))
        }
        replace(sel, with: s, select: NSRange(location: sel.location + s.length, length: 0))
    }

    /// 画像ならそのまま入れ、それ以外はファイルとして保存して「📎 名前」を入れる（タップで開く）。
    func insertFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
           let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            insertImages([image])
            return
        }
        guard let tv = textView, let stored = store.storeFile(from: url) else { return }
        let sel = tv.selectedRange
        let plain = MempText.cleaned(tv.typingAttributes)
        var attrs = plain
        attrs[.link] = URL(string: "memp-file://attachment")
        attrs[.mempFile] = stored
        let s = NSMutableAttributedString(string: "📎 " + url.lastPathComponent, attributes: attrs)
        s.append(NSAttributedString(string: " ", attributes: plain))
        replace(sel, with: s, select: NSRange(location: sel.location + s.length, length: 0))
    }

    // MARK: - その他

    func copyMarkdown() {
        guard let tv = textView else { return }
        UIPasteboard.general.string = MempText.markdown(tv.attributedText)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func find() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        tv.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    func focus() {
        textView?.becomeFirstResponder()
    }

    /// 画面を離れたあと、ツールキットとの参照を切る。
    func detach() {
        textView?.inputAccessoryView = nil
        toolkitHost = nil
    }
}
