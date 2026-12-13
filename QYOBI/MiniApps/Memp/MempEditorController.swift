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
    private var decorationTimer: Timer?
    /// チェックボックスをタップしたときは、キーボードを出さない
    private var suppressEditing = false
    /// キーボードを閉じたあとも選択範囲を見せるための表示
    private var selectionOverlay: UIView?

    init(noteID: UUID) {
        self.noteID = noteID
        super.init()
        let center = NotificationCenter.default
        for name in [Notification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            center.addObserver(self, selector: #selector(undoChanged), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(appWillResign), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardChanged(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardChanged(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    /// 入力欄はキーボードの下まで広げ、文字がツールキットの後ろに透けて見えるようにする。
    /// スクロールできる範囲だけ、キーボードとツールキットのぶん下を空ける。
    @objc private func keyboardChanged(_ note: Notification) {
        guard let tv = textView, tv.window != nil else { return }
        var overlap: CGFloat = 0
        if note.name != UIResponder.keyboardWillHideNotification,
           let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue {
            let local = tv.convert(frame, from: nil)
            overlap = max(0, tv.bounds.maxY - local.minY)
        }
        let inset = max(0, overlap - tv.safeAreaInsets.bottom)
        tv.contentInset.bottom = inset
        tv.verticalScrollIndicatorInsets.bottom = inset
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        saveTimer?.invalidate()
        decorationTimer?.invalidate()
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
        tv.delegate = self
        textView = tv
        applyDecorations()

        // チェックボックスとリンクのタップ
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        tv.addGestureRecognizer(tap)

        // キーボードの上のツールキット
        let host = UIHostingController(rootView: MempToolkit(controller: self))
        host.view.backgroundColor = .clear
        host.view.frame = CGRect(x: 0, y: 0, width: 400, height: 60)
        host.view.autoresizingMask = .flexibleWidth
        host.view.isOpaque = false
        host.safeAreaRegions = []
        tv.inputAccessoryView = host.view
        toolkitHost = host

        // 新しいメモはすぐ書き始める
        if body.length == 0 {
            DispatchQueue.main.async { tv.becomeFirstResponder() }
        }
        return tv
    }

    /// メモごとのテーマ。入力欄・キーボード・ツールキットに合わせる。
    func applyTheme(_ style: UIUserInterfaceStyle) {
        guard let tv = textView else { return }
        if tv.overrideUserInterfaceStyle != style {
            tv.overrideUserInterfaceStyle = style
            toolkitHost?.overrideUserInterfaceStyle = style
            tv.keyboardAppearance = style == .dark ? .dark : (style == .light ? .light : .default)
            if tv.isFirstResponder { tv.reloadInputViews() }
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let tv = textView, !tv.isFirstResponder, checkboxIndex(at: touch.location(in: tv)) != nil {
            suppressEditing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.suppressEditing = false }
        }
        return true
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
        hideSelectionOverlay()
        DispatchQueue.main.async { self.updateUndo() }
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            self?.save()
        }
        scheduleDecorations()
    }

    private func scheduleDecorations() {
        decorationTimer?.invalidate()
        decorationTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            self?.applyDecorations()
        }
    }

    /// 文字は変えずに見た目だけ整える：1行目をタイトルに、リンク、リストのぶら下げ。
    private func applyDecorations() {
        guard let tv = textView else { return }
        // 日本語の変換中はさわらない
        guard tv.markedTextRange == nil else {
            scheduleDecorations()
            return
        }
        let typing = tv.typingAttributes
        let storage = tv.textStorage
        storage.beginEditing()
        enforceTitle(storage)
        MempText.applyLinks(storage)
        MempText.applyParagraphStyles(storage)
        storage.endEditing()
        tv.typingAttributes = MempText.cleaned(typing)
        syncTypingStyle()
    }

    /// 1行目は常にタイトルの書式
    private func enforceTitle(_ storage: NSTextStorage) {
        let ns = storage.string as NSString
        guard ns.length > 0, let first = MempText.lineRanges(ns).first, first.length > 0 else { return }
        var needs = false
        storage.enumerateAttribute(.mempStyle, in: first) { value, _, stop in
            if (value as? String) != MempTextStyle.title.rawValue {
                needs = true
                stop.pointee = true
            }
        }
        guard needs else { return }
        storage.addAttribute(.mempStyle, value: MempTextStyle.title.rawValue, range: first)
        MempText.restyle(storage, range: first)
    }

    /// 1行目で打つ文字はタイトル、2行目以降で打つ文字は本文（タイトルを引き継がない）
    private func syncTypingStyle() {
        guard let tv = textView, tv.markedTextRange == nil else { return }
        let ns = tv.textStorage.string as NSString
        let newline = ns.range(of: "\n")
        let firstEnd = newline.location == NSNotFound ? ns.length : newline.location
        var typing = tv.typingAttributes
        let style = typing[.mempStyle] as? String
        if tv.selectedRange.location <= firstEnd {
            guard style != MempTextStyle.title.rawValue else { return }
            typing[.mempStyle] = MempTextStyle.title.rawValue
        } else {
            guard style == MempTextStyle.title.rawValue else { return }
            typing[.mempStyle] = MempTextStyle.body.rawValue
        }
        tv.typingAttributes = MempText.cleaned(typing)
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

    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        !suppressEditing
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        hideSelectionOverlay()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        showSelectionOverlay()
    }

    func textViewDidChange(_ textView: UITextView) {
        textChanged()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        if textView.typingAttributes[.link] != nil || textView.typingAttributes[.mempFile] != nil || textView.typingAttributes[.mempCheck] != nil {
            textView.typingAttributes = MempText.cleaned(textView.typingAttributes)
        }
        syncTypingStyle()
        if textView.isFirstResponder {
            hideSelectionOverlay()
        } else {
            showSelectionOverlay()
        }
        if showFormat { formatRevision += 1 }
    }

    /// 改行したとき：リストは次の項目を作り、空の項目ならリストを終える。インデントは引き継ぐ。見出しの次は本文に戻す。
    func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", range.length == 0, tv.markedTextRange == nil else { return true }
        let storage = tv.textStorage
        let ns = storage.string as NSString
        let paragraph = ns.paragraphRange(for: NSRange(location: range.location, length: 0))
        var line = paragraph
        if line.length > 0 && ns.character(at: NSMaxRange(line) - 1) == 10 { line.length -= 1 }
        let p = MempText.prefix(in: storage, line: line)
        let style = tv.typingAttributes[.mempStyle] as? String ?? MempTextStyle.body.rawValue
        let isHeading = style != MempTextStyle.body.rawValue && style != MempTextStyle.mono.rawValue
        guard p.kind != nil || p.tabs > 0 || isHeading else { return true }

        var attrs = tv.typingAttributes
        attrs[.mempDone] = nil
        if isHeading { attrs[.mempStyle] = MempTextStyle.body.rawValue }
        attrs = MempText.cleaned(attrs)

        // 空の項目で改行するとリストを終える
        if p.kind != nil && line.length == p.length && range.location == line.location + p.length {
            replace(
                NSRange(location: line.location, length: p.length),
                with: NSAttributedString(string: String(repeating: "\t", count: p.tabs), attributes: attrs),
                select: NSRange(location: line.location + p.tabs, length: 0)
            )
            renumberLists()
            tv.typingAttributes = attrs
            return false
        }

        var next = String(repeating: "\t", count: p.tabs)
        if let kind = p.kind {
            next += kind == .number ? "\(p.number + 1). " : kind.marker(0)
        }
        let insert = NSMutableAttributedString(string: "\n", attributes: attrs)
        insert.append(MempText.attributedPrefix(next, attrs: attrs))
        replace(range, with: insert, select: NSRange(location: range.location + insert.length, length: 0))
        renumberLists()
        tv.typingAttributes = attrs
        return false
    }

    // MARK: - タップ（チェックボックス・リンク）

    /// タップした場所にあるチェックボックスの位置
    private func checkboxIndex(at point: CGPoint) -> Int? {
        guard let tv = textView, let position = tv.closestPosition(to: point) else { return nil }
        let index = tv.offset(from: tv.beginningOfDocument, to: position)
        let storage = tv.textStorage
        for i in [index, index - 1] where i >= 0 && i < storage.length {
            guard storage.attribute(.mempCheck, at: i, effectiveRange: nil) != nil, hits(i, point) else { continue }
            return i
        }
        return nil
    }

    private func hits(_ i: Int, _ point: CGPoint) -> Bool {
        guard let tv = textView,
              let start = tv.position(from: tv.beginningOfDocument, offset: i),
              let end = tv.position(from: start, offset: 1),
              let range = tv.textRange(from: start, to: end) else { return false }
        return tv.firstRect(for: range).insetBy(dx: -10, dy: -8).contains(point)
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let tv = textView, g.state == .ended else { return }
        let point = g.location(in: tv)
        if let i = checkboxIndex(at: point) {
            toggleCheck(at: i)
            return
        }
        guard let position = tv.closestPosition(to: point) else { return }
        let index = tv.offset(from: tv.beginningOfDocument, to: position)
        let storage = tv.textStorage
        for i in [index, index - 1] where i >= 0 && i < storage.length && hits(i, point) {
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

    /// チェックを切り替え、その行の文字に取り消し線を付ける／外す。
    private func toggleCheck(at index: Int) {
        guard let tv = textView else { return }
        let storage = tv.textStorage
        let ns = storage.string as NSString
        var line = ns.paragraphRange(for: NSRange(location: index, length: 0))
        if line.length > 0 && ns.character(at: NSMaxRange(line) - 1) == 10 { line.length -= 1 }
        let p = MempText.prefix(in: storage, line: line)
        guard p.kind == .check else { return }
        let checked = !p.checked

        let newLine = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: line))
        let local = index - line.location
        newLine.replaceCharacters(
            in: NSRange(location: local, length: 1),
            with: MempText.checkbox(checked, attrs: newLine.attributes(at: local, effectiveRange: nil))
        )
        let content = NSRange(location: p.length, length: newLine.length - p.length)
        if content.length > 0 {
            if checked {
                newLine.addAttribute(.mempDone, value: true, range: content)
            } else {
                newLine.removeAttribute(.mempDone, range: content)
            }
            MempText.restyle(newLine, range: content)
        }
        replace(line, with: newLine, select: tv.selectedRange)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - 選択範囲の表示

    private func showSelectionOverlay() {
        hideSelectionOverlay()
        guard let tv = textView, !tv.isFirstResponder, tv.selectedRange.length > 0,
              let range = tv.selectedTextRange else { return }
        let overlay = UIView(frame: .zero)
        overlay.isUserInteractionEnabled = false
        let color = tv.tintColor.withAlphaComponent(0.22)
        for rect in tv.selectionRects(for: range) where rect.rect.width > 0 && rect.rect.height > 0 {
            let piece = UIView(frame: rect.rect)
            piece.backgroundColor = color
            piece.layer.cornerRadius = 2
            overlay.addSubview(piece)
        }
        tv.addSubview(overlay)
        selectionOverlay = overlay
    }

    private func hideSelectionOverlay() {
        selectionOverlay?.removeFromSuperview()
        selectionOverlay = nil
    }

    // MARK: - 行の操作

    /// 選択中の段落の範囲と、その中の各行（改行を除く）
    private func selectedLines() -> (block: NSRange, lines: [NSRange], text: NSAttributedString)? {
        guard let tv = textView else { return nil }
        let ns = tv.textStorage.string as NSString
        let block = ns.paragraphRange(for: tv.selectedRange)
        let text = tv.textStorage.attributedSubstring(from: block)
        return (block, MempText.lineRanges(text.string as NSString), text)
    }

    /// 選択中の各行の先頭（インデントとリストの記号）を書き換える。nilを返した行はそのまま。
    private func rewritePrefixes(_ make: (_ index: Int, _ prefix: MempLinePrefix) -> String?) {
        guard let tv = textView, let selected = selectedLines() else { return }
        let (block, lines) = (selected.block, selected.lines)
        let sel = tv.selectedRange
        let newBlock = NSMutableAttributedString(attributedString: selected.text)
        var changed = false
        var caretDelta = 0
        for (i, line) in lines.enumerated().reversed() {
            let p = MempText.prefix(in: newBlock, line: line)
            guard let newPrefix = make(i, p) else { continue }
            let attrs: [NSAttributedString.Key: Any]
            if line.length > p.length {
                attrs = newBlock.attributes(at: line.location + p.length, effectiveRange: nil)
            } else if line.length > 0 {
                attrs = newBlock.attributes(at: line.location, effectiveRange: nil)
            } else {
                attrs = tv.typingAttributes
            }
            let prefix = MempText.attributedPrefix(newPrefix, attrs: attrs)
            newBlock.replaceCharacters(in: NSRange(location: line.location, length: p.length), with: prefix)
            // リストを外したチェック済みの行は、取り消し線も外す
            if p.kind == .check && !newPrefix.contains("☐") && !newPrefix.contains("☑") {
                let content = NSRange(location: line.location + prefix.length, length: line.length - p.length)
                if content.length > 0 {
                    newBlock.removeAttribute(.mempDone, range: content)
                    MempText.restyle(newBlock, range: content)
                }
            }
            changed = true
            if i == 0 { caretDelta = prefix.length - p.length }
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
        renumberLists()
        applyDecorations()
    }

    /// 番号付きリストを1から振り直す（同じインデントで続いている項目ごと）。
    private func renumberLists() {
        guard let tv = textView else { return }
        let storage = tv.textStorage
        let ns = storage.string as NSString
        var counters: [Int: Int] = [:]
        var fixes: [(NSRange, String)] = []
        for line in MempText.lineRanges(ns) {
            let p = MempText.prefix(in: storage, line: line)
            guard let kind = p.kind else {
                counters = [:]
                continue
            }
            counters = counters.filter { $0.key <= p.tabs }
            if kind == .number {
                let n = (counters[p.tabs] ?? 0) + 1
                counters[p.tabs] = n
                if n != p.number {
                    let digits = NSRange(location: line.location + p.tabs, length: ("\(p.number)" as NSString).length)
                    fixes.append((digits, "\(n)"))
                }
            } else {
                counters[p.tabs] = nil
            }
        }
        guard !fixes.isEmpty else { return }
        var sel = tv.selectedRange
        for (range, text) in fixes.reversed() {
            let delta = (text as NSString).length - range.length
            if range.location < sel.location { sel.location += delta }
            let attrs = storage.attributes(at: range.location, effectiveRange: nil)
            replace(range, with: NSAttributedString(string: text, attributes: attrs), select: nil)
        }
        if NSMaxRange(sel) <= storage.length { tv.selectedRange = sel }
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
        let all = selected.lines.allSatisfy { MempText.prefix(in: selected.text, line: $0).kind == kind }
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
        renumberLists()
        applyDecorations()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - 書式

    /// 書式シートを開く。キーボードは閉じるが、選択範囲は見えたままにする。
    func openFormat() {
        guard let tv = textView else { return }
        tv.inputView = UIView(frame: .zero)
        tv.inputAccessoryView = nil
        if tv.isFirstResponder {
            tv.reloadInputViews()
        } else {
            tv.becomeFirstResponder()
        }
        showFormat = true
    }

    /// 書式シートを閉じたらキーボードとツールキットを戻す。
    func closeFormat() {
        guard let tv = textView else { return }
        tv.inputView = nil
        tv.inputAccessoryView = toolkitHost?.view
        if tv.isFirstResponder { tv.reloadInputViews() }
    }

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
        applyDecorations()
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
        var attrs = tv.typingAttributes
        attrs[.mempDone] = nil
        attrs = MempText.cleaned(attrs)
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
