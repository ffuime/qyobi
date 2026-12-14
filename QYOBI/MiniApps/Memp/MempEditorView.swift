import SwiftUI
import UIKit
import PhotosUI
import VisionKit
import QuickLook

/// メモ入力欄の画面。左上は戻る、右上に取り消し／やり直しと「その他」。
struct MempEditorView: View {
    let noteID: UUID

    @ObservedObject private var store = MempStore.shared
    @StateObject private var controller: MempEditorController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.qyobiNavigator) private var navigator
    @Environment(\.colorScheme) private var appScheme
    @State private var moveRequest: MempMoveRequest?
    @State private var confirmDelete = false
    @State private var photoItems: [PhotosPickerItem] = []

    init(noteID: UUID) {
        self.noteID = noteID
        _controller = StateObject(wrappedValue: MempEditorController(noteID: noteID))
    }

    var body: some View {
        let note = store.note(noteID)
        let dark = isDark(note)

        MempTextView(controller: controller, style: note?.theme == nil ? .unspecified : (dark ? .dark : .light))
            // キーボードで縮めない（ツールキットの後ろにも文字を出す）
            .ignoresSafeArea(.keyboard, edges: .bottom)
            // ツールバーやホームバーの下まで広げ、文字はその後ろに透けてスクロールする
            .ignoresSafeArea(.container, edges: .vertical)
            .background(Color(.systemBackground).ignoresSafeArea())
            // メモごとのテーマ：ツールバーやメニュー、キーボードまでそろえる
            .preferredColorScheme(note?.theme == nil ? nil : (dark ? .dark : .light))
            .navigationBarTitleDisplayMode(.inline)
            .modifier(MempToolbar(
                showGroup: controller.canUndo || controller.canRedo,
                showSingle: true,
                group: undoButtons,
                single: moreMenu(note, dark: dark)
            ))
            .sheet(isPresented: $controller.showFormat, onDismiss: controller.closeFormat) {
                MempFormatSheet(controller: controller)
            }
            .sheet(isPresented: $controller.showProperties) {
                if let note { MempPropertiesView(note: note, folderName: note.folderID.flatMap { store.folder($0)?.name }) }
            }
            .sheet(item: $moveRequest) { request in
                MempMoveSheet(request: request)
            }
            .photosPicker(isPresented: $controller.showPhotos, selection: $photoItems, maxSelectionCount: 10, matching: .images)
            .onChange(of: photoItems) {
                let items = photoItems
                guard !items.isEmpty else { return }
                photoItems = []
                Task {
                    var images: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                            images.append(image)
                        }
                    }
                    controller.insertImages(images)
                }
            }
            .fileImporter(isPresented: $controller.showFiles, allowedContentTypes: [.item]) { result in
                if case .success(let url) = result { controller.insertFile(url) }
            }
            .fullScreenCover(isPresented: $controller.showCamera) {
                MempCameraPicker(
                    onImage: { controller.insertImages([$0]) },
                    onClose: { controller.showCamera = false }
                )
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $controller.showScanner) {
                MempDocumentScanner(
                    onScan: { controller.insertImages($0) },
                    onClose: { controller.showScanner = false }
                )
                .ignoresSafeArea()
            }
            .quickLookPreview($controller.previewURL)
            .confirmationDialog("このメモを削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("削除", role: .destructive) {
                    controller.markDeleted()
                    store.delete([noteID])
                    if let navigator { navigator.pop() } else { dismiss() }
                }
            }
            .onDisappear { controller.finish() }
    }

    private func isDark(_ note: MempNote?) -> Bool {
        switch note?.theme {
        case .dark: return true
        case .light: return false
        case nil: return appScheme == .dark
        }
    }

    // MARK: - ツールバー

    /// 取り消し／やり直し（できるものだけ表示）
    @ViewBuilder
    private var undoButtons: some View {
        if controller.canUndo {
            Button("取り消す", systemImage: "arrow.uturn.backward") { controller.undo() }
                .id("undo")
        }
        if controller.canRedo {
            Button("やり直す", systemImage: "arrow.uturn.forward") { controller.redo() }
                .id("redo")
        }
    }

    private func moreMenu(_ note: MempNote?, dark: Bool) -> some View {
        Menu {
            ControlGroup {
                Button("スキャン", systemImage: "document.viewfinder.fill") { controller.showScanner = true }
                    .disabled(!VNDocumentCameraViewController.isSupported)
                Button(note?.pinned == true ? "ピンを外す" : "ピン留め", systemImage: "pin.fill") {
                    store.update(noteID) { $0.pinned.toggle() }
                }
                Button(note?.locked == true ? "ロック解除" : "ロック", systemImage: "lock.fill") {
                    controller.save()
                    store.toggleLock(noteID)
                }
            }
            Button("全文をコピー", systemImage: "doc.on.clipboard.fill") { controller.copyMarkdown() }
            Button("メモ内を検索", systemImage: "text.magnifyingglass") { controller.find() }
            Button("フォルダを移動", systemImage: "folder.fill") { moveRequest = MempMoveRequest(notes: [noteID]) }
            Button(dark ? "ライトテーマにする" : "ダークテーマにする", systemImage: dark ? "sun.min.fill" : "moon.stars.fill") {
                store.update(noteID) { $0.theme = dark ? .light : .dark }
            }
            Divider()
            Button("プロパティ", systemImage: "wrench.adjustable") {
                controller.save()
                controller.showProperties = true
            }
            Button(role: .destructive) { confirmDelete = true } label: {
                MempDeleteLabel()
            }
        } label: {
            Label("その他", systemImage: "ellipsis")
        }
    }
}

// MARK: - 入力欄

struct MempTextView: UIViewRepresentable {
    let controller: MempEditorController
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> UITextView {
        let tv = controller.makeTextView()
        controller.applyTheme(style)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        controller.applyTheme(style)
    }
}

// MARK: - ツールキット（キーボードの上）

/// 書式・インデント・上下移動・添付・リスト。
/// ツールキットのどこでも、左右にスワイプでインデント、上下にスワイプで行の移動。
struct MempToolkit: View {
    @ObservedObject var controller: MempEditorController

    var body: some View {
        HStack(spacing: 0) {
            Button { controller.openFormat() } label: {
                toolIcon("textformat")
            }
            .accessibilityLabel("書式")

            Menu {
                Button("右にインデント", systemImage: "increase.indent") { controller.indent(1) }
                Button("左にインデント", systemImage: "decrease.indent") { controller.indent(-1) }
            } label: {
                toolIcon(controller.lastIndent > 0 ? "increase.indent" : "decrease.indent")
            } primaryAction: {
                controller.indent(controller.lastIndent)
            }
            .accessibilityLabel("インデント")

            Menu {
                Button("上へ移動", systemImage: "arrow.up.to.line.alt") { controller.moveLine(-1) }
                Button("下へ移動", systemImage: "arrow.down.to.line.alt") { controller.moveLine(1) }
            } label: {
                toolIcon(controller.lastMove < 0 ? "arrow.up.to.line.alt" : "arrow.down.to.line.alt")
            } primaryAction: {
                controller.moveLine(controller.lastMove)
            }
            .accessibilityLabel("行を移動")

            Menu {
                Button("ファイルを添付", systemImage: "paperclip") { controller.showFiles = true }
                Button("ライブラリから挿入", systemImage: "photo.on.rectangle") { controller.showPhotos = true }
                Button("写真を撮る", systemImage: "camera") { controller.showCamera = true }
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                Button("書類をスキャン", systemImage: "document.viewfinder") { controller.showScanner = true }
                    .disabled(!VNDocumentCameraViewController.isSupported)
            } label: {
                toolIcon("photo")
            }
            .accessibilityLabel("添付")

            Menu {
                ForEach(MempListKind.allCases) { kind in
                    Button(kind.label, systemImage: kind.symbol) { controller.setList(kind) }
                }
            } label: {
                toolIcon("list.bullet")
            }
            .accessibilityLabel("リスト")
        }
        .tint(.primary)
        .padding(.horizontal, 6)
        .modifier(MempToolkitBackground())
        .contentShape(Capsule())
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let t = value.translation
                    if abs(t.width) > abs(t.height) {
                        controller.indent(t.width > 0 ? 1 : -1)
                    } else {
                        controller.moveLine(t.height < 0 ? -1 : 1)
                    }
                }
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 19, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }
}

private struct MempToolkitBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}

// MARK: - 書式シート

/// 書式のシート。テキストスタイルと、太字・斜体・下線・取り消し線はそれぞれ1つのつながった入れ物にまとめる。
struct MempFormatSheet: View {
    @ObservedObject var controller: MempEditorController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let _ = controller.formatRevision
        let current = controller.currentStyle
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                joined(MempTextStyle.allCases.map { s in
                    JoinedItem(id: s.rawValue, selected: s == current, label: AnyView(
                        Text(s.label)
                            .font(previewFont(s))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    )) { controller.applyStyle(s) }
                })

                joined([
                    toggleItem("bold", key: .mempBold, label: "太字"),
                    toggleItem("italic", key: .mempItalic, label: "斜体"),
                    toggleItem("underline", key: .mempUnderline, label: "下線"),
                    toggleItem("strikethrough", key: .mempStrike, label: "取り消し線"),
                ])

                colorRow(title: "文字色") {
                    swatch(color: Color(.label), selected: controller.currentColor == nil, label: "標準") {
                        controller.setValue(.mempColor, nil)
                    }
                    ForEach(MempTextColor.allCases) { c in
                        swatch(color: Color(c.uiColor), selected: controller.currentColor == c, label: c.rawValue) {
                            controller.setValue(.mempColor, c.rawValue)
                        }
                    }
                }

                colorRow(title: "ハイライト") {
                    Button { controller.setValue(.mempHighlight, nil) } label: {
                        Image(systemName: "nosign")
                            .font(.system(size: 18))
                            .frame(width: 32, height: 32)
                            .foregroundStyle(.secondary)
                            .overlay(Circle().strokeBorder(controller.currentHighlight == nil ? Color.primary : .clear, lineWidth: 2).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ハイライトなし")
                    ForEach(MempHighlight.allCases) { h in
                        swatch(color: Color(h.uiColor.withAlphaComponent(0.8)), selected: controller.currentHighlight == h, label: h.rawValue) {
                            controller.setValue(.mempHighlight, h.rawValue)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .navigationTitle("書式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(400)])
        .presentationBackgroundInteraction(.enabled)
    }

    private struct JoinedItem: Identifiable {
        let id: String
        let selected: Bool
        let label: AnyView
        let action: () -> Void
    }

    /// つながった1つの入れ物。区切り線で仕切り、選んでいるものは濃く。
    private func joined(_ items: [JoinedItem]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: 1, height: 22)
                        .opacity(item.selected || items[index - 1].selected ? 0 : 1)
                }
                Button(action: item.action) {
                    item.label
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(item.selected ? Color.primary.opacity(0.14) : .clear)
                                .padding(3)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.selected ? .isSelected : [])
            }
        }
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func toggleItem(_ symbol: String, key: NSAttributedString.Key, label: String) -> JoinedItem {
        JoinedItem(id: symbol, selected: controller.isOn(key), label: AnyView(
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .accessibilityLabel(label)
        )) { controller.toggle(key) }
    }

    private func previewFont(_ s: MempTextStyle) -> Font {
        switch s {
        case .title: return .system(size: 17, weight: .bold)
        case .heading: return .system(size: 15, weight: .bold)
        case .subheading: return .system(size: 14, weight: .semibold)
        case .body: return .system(size: 14)
        case .mono: return .system(size: 13, design: .monospaced)
        }
    }

    private func colorRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) { content() }
                    .padding(4)
            }
        }
    }

    private func swatch(color: Color, selected: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 32, height: 32)
                .overlay(Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 2).padding(-3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - プロパティ

struct MempPropertiesView: View {
    let note: MempNote
    let folderName: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let text = note.text
        NavigationStack {
            Form {
                Section {
                    LabeledContent("タイトル", value: note.title)
                    LabeledContent("フォルダ", value: folderName ?? "なし")
                    LabeledContent("作成日時", value: note.created.formatted(date: .long, time: .shortened))
                    LabeledContent("更新日時", value: note.modified.formatted(date: .long, time: .shortened))
                }
                Section("文字数") {
                    LabeledContent("文字数", value: "\(text.count)")
                    LabeledContent("空白・改行を除く", value: "\(text.filter { !$0.isWhitespace }.count)")
                    LabeledContent("単語数", value: "\(wordCount(text))")
                    LabeledContent("行数", value: "\(text.isEmpty ? 0 : text.components(separatedBy: "\n").count)")
                    LabeledContent("段落数", value: "\(text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count)")
                    LabeledContent("画像", value: "\(note.attachmentCount)")
                }
                Section {
                    LabeledContent("ピン留め", value: note.pinned ? "オン" : "オフ")
                    LabeledContent("ロック", value: note.locked ? "オン" : "オフ")
                    LabeledContent("テーマ", value: note.theme == .dark ? "ダーク" : note.theme == .light ? "ライト" : "アプリに合わせる")
                }
            }
            .navigationTitle("プロパティ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func wordCount(_ text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { _, _, _, _ in
            count += 1
        }
        return count
    }
}

// MARK: - カメラ・スキャン

struct MempCameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: MempCameraPicker
        init(_ parent: MempCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onClose()
        }
    }
}

struct MempDocumentScanner: UIViewControllerRepresentable {
    let onScan: ([UIImage]) -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: MempDocumentScanner
        init(_ parent: MempDocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let images = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            parent.onScan(images)
            parent.onClose()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.onClose()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onClose()
        }
    }
}
