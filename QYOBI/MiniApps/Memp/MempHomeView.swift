import SwiftUI
import UIKit

/// シンプルメモ Memp。
struct MempView: View {
    var body: some View {
        MempListScreen(folderID: nil)
    }
}

/// トップ（folderID = nil）と、フォルダの中の画面。
/// トップは上にフォルダの一覧、下にフォルダにかかわらずすべてのメモ。
struct MempListScreen: View {
    let folderID: UUID?

    @ObservedObject private var store = MempStore.shared
    @AppStorage("memp.sort") private var sort: MempSortKey = .modified
    @AppStorage("memp.ascending") private var ascending = false
    @AppStorage("memp.layout") private var layout: MempLayout = .grid
    @AppStorage("memp.grouping") private var grouping: MempGrouping = .none

    @State private var query = ""
    @State private var selecting = false
    @State private var selection: Set<UUID> = []
    @State private var openNote: UUID?
    @State private var openFolder: UUID?
    @State private var folderEditor: MempFolderEditTarget?
    @State private var moveRequest: MempMoveRequest?
    @State private var confirmDelete = false

    private var isRoot: Bool { folderID == nil }

    private var visibleFolders: [MempFolder] {
        guard isRoot else { return [] }
        let all = store.sortedFolders
        guard !query.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var sections: [MempSection] {
        var notes = folderID.map { id in store.notes.filter { $0.folderID == id } } ?? store.notes
        if !query.isEmpty {
            notes = notes.filter { !$0.locked && $0.text.localizedCaseInsensitiveContains(query) }
        }
        return MempStore.sections(notes, sort: sort, ascending: ascending, grouping: grouping)
    }

    var body: some View {
        let sections = self.sections
        let folders = visibleFolders

        Group {
            if layout == .list {
                listContent(sections, folders: folders)
            } else {
                gridContent(sections, folders: folders)
            }
        }
        // 中身が空でも画面いっぱいに広げる
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        // 右下のボタンに隠れないよう、下に余白を入れる
        .contentMargins(.bottom, 100, for: .scrollContent)
        .overlay {
            if sections.isEmpty && folders.isEmpty {
                Group {
                    if query.isEmpty {
                        ContentUnavailableView("メモがありません", systemImage: "note.text", description: Text("右下のボタンで新しいメモを作れます。"))
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
                // 上の検索欄の操作をふさがない
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !selecting {
                MempFAB(onTap: newNote, onLongPress: { folderEditor = .new })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        // タイトルと検索欄は画面の中身に置き、戻るスワイプのときも一緒に動くようにする
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(MempToolbar(showGroup: true, showSingle: selecting, group: toolbarGroup, single: doneButton))
        .navigationDestination(item: $openNote) { id in
            MempEditorView(noteID: id)
        }
        .navigationDestination(item: $openFolder) { id in
            MempListScreen(folderID: id)
        }
        .sheet(item: $folderEditor) { target in
            MempFolderEditor(target: target)
        }
        .sheet(item: $moveRequest) { request in
            MempMoveSheet(request: request) {
                selecting = false
            }
        }
        .confirmationDialog("\(selection.count)件のメモを削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive) {
                store.delete(selection)
                withAnimation(.snappy) { selecting = false }
            }
        }
        .onChange(of: selecting) {
            if !selecting { selection = [] }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    // MARK: - リスト表示

    private func listContent(_ sections: [MempSection], folders: [MempFolder]) -> some View {
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 8, trailing: 4))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !folders.isEmpty {
                Section("フォルダ") {
                    ForEach(folders) { folderRow($0) }
                }
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.notes) { noteRow($0) }
                } header: {
                    if let title = section.title { Text(title) }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func noteRow(_ note: MempNote) -> some View {
        Button { tap(note) } label: {
            MempNoteRow(note: note, selected: selecting ? selection.contains(note.id) : nil)
        }
        .foregroundStyle(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { store.delete([note.id]) } label: {
                Label("削除", systemImage: "trash.fill").labelStyle(.iconOnly)
            }
            .tint(.red)
        }
        .swipeActions(edge: .leading) {
            Button { store.update(note.id) { $0.pinned.toggle() } } label: {
                Label(note.pinned ? "ピンを外す" : "ピン留め", systemImage: "pin.fill").labelStyle(.iconOnly)
            }
            .tint(.orange)
            Button { moveRequest = MempMoveRequest(notes: [note.id]) } label: {
                Label("フォルダを移動", systemImage: "folder.fill").labelStyle(.iconOnly)
            }
            .tint(.mempNavyAdaptive)
        }
        .contextMenu {
            noteMenu(note)
        } preview: {
            MempNotePreview(note: note)
        }
    }

    // MARK: - グリッド表示

    private func gridContent(_ sections: [MempSection], folders: [MempFolder]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                    .padding(.horizontal, 4)
                if !folders.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("フォルダ")
                        folderList(folders)
                    }
                }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        if let title = section.title { sectionHeader(title) }
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 3),
                            spacing: 18
                        ) {
                            ForEach(section.notes) { gridCell($0) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 大きなタイトルと検索欄（スクロールすると一緒に隠れる）
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(folderID.flatMap { store.folder($0)?.name } ?? "Memp")
                .font(.largeTitle.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            MempSearchField(text: $query)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .padding(.leading, 4)
    }

    /// スクロールの中に埋め込む、高さ固定のフォルダ一覧（スワイプ操作のためにListを使う）。
    private func folderList(_ folders: [MempFolder]) -> some View {
        let rowHeight: CGFloat = 46
        return List {
            ForEach(folders) { folder in
                folderRow(folder)
                    .frame(height: rowHeight)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(Color(.secondarySystemGroupedBackground))
            }
        }
        .listStyle(.plain)
        .scrollDisabled(true)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, rowHeight)
        .frame(height: CGFloat(folders.count) * rowHeight)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func gridCell(_ note: MempNote) -> some View {
        Button { tap(note) } label: {
            MempNoteCard(note: note, selected: selecting ? selection.contains(note.id) : nil)
        }
        .buttonStyle(.plain)
        .contextMenu {
            noteMenu(note)
        } preview: {
            MempNotePreview(note: note)
        }
    }

    // MARK: - フォルダ

    private func folderRow(_ folder: MempFolder) -> some View {
        Button { openFolder = folder.id } label: {
            MempFolderLabel(folder: folder, count: store.count(in: folder.id))
        }
        .foregroundStyle(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { store.deleteFolder(folder.id) } label: {
                Label("削除", systemImage: "trash.fill").labelStyle(.iconOnly)
            }
            .tint(.red)
        }
        .swipeActions(edge: .leading) {
            Button { folderEditor = .edit(folder.id) } label: {
                Label("編集", systemImage: "pencil").labelStyle(.iconOnly)
            }
            .tint(.gray)
            Button { store.updateFolder(folder.id) { $0.pinned.toggle() } } label: {
                Label(folder.pinned ? "ピンを外す" : "ピン留め", systemImage: "pin.fill").labelStyle(.iconOnly)
            }
            .tint(.orange)
        }
    }

    // MARK: - メモの操作

    @ViewBuilder
    private func noteMenu(_ note: MempNote) -> some View {
        Button("複製", systemImage: "doc.on.doc.fill") { store.duplicate(note.id) }
        Button("フォルダを移動", systemImage: "folder.fill") { moveRequest = MempMoveRequest(notes: [note.id]) }
        Button(note.locked ? "ロックを解除" : "メモのロック", systemImage: note.locked ? "lock.open.fill" : "lock.fill") {
            store.toggleLock(note.id)
        }
        Button(role: .destructive) { store.delete([note.id]) } label: {
            MempDeleteLabel()
        }
    }

    private func tap(_ note: MempNote) {
        if selecting {
            if selection.contains(note.id) { selection.remove(note.id) } else { selection.insert(note.id) }
            return
        }
        if note.locked {
            Task {
                if await MempLock.authenticate("ロックされたメモを開きます") {
                    openNote = note.id
                }
            }
        } else {
            openNote = note.id
        }
    }

    private func newNote() {
        openNote = store.createNote(in: folderID)
    }

    // MARK: - ツールバー

    /// 通常: 並び替え・選択・その他 / 選択中: フォルダ移動・削除（＋離れた黒背景の選択ボタン）
    @ViewBuilder
    private var toolbarGroup: some View {
        if selecting {
            Button("フォルダを移動", systemImage: "folder.fill") {
                moveRequest = MempMoveRequest(notes: selection)
            }
            .disabled(selection.isEmpty)
            .id("move")
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                MempDeleteLabel()
            }
            .tint(.red)
            .disabled(selection.isEmpty)
            .id("delete")
        } else {
            Menu {
                Picker("並び替え", selection: $sort) {
                    ForEach(MempSortKey.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                Divider()
                Picker("順序", selection: $ascending) {
                    Label("昇順", systemImage: "arrow.up").tag(true)
                    Label("降順", systemImage: "arrow.down").tag(false)
                }
                .pickerStyle(.inline)
            } label: {
                Label("並び替え", systemImage: "arrow.up.arrow.down")
            }
            .id("sort")
            Button("選択", systemImage: "checkmark.app") {
                withAnimation(.snappy) { selecting = true }
            }
            .id("select")
            Menu {
                Menu {
                    Picker("表示", selection: $layout) {
                        Label("グリッド表示", systemImage: "app.grid.2x2.fill").tag(MempLayout.grid)
                        Label("リスト表示", systemImage: "list.bullet").tag(MempLayout.list)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("表示", systemImage: "eye")
                }
                Menu {
                    Picker("グループ化", selection: $grouping) {
                        ForEach(MempGrouping.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("グループ化", systemImage: "rectangle.3.group.fill")
                }
                Button("新規フォルダ", systemImage: "folder.fill.badge.plus") { folderEditor = .new }
            } label: {
                Label("その他", systemImage: "ellipsis")
            }
            .id("more")
        }
    }

    /// 選択を終える、黒背景（ダークでは白背景）のボタン
    @ViewBuilder
    private var doneButton: some View {
        let button = Button("選択を終了", systemImage: "checkmark.app.fill") {
            withAnimation(.snappy) { selecting = false }
        }
        .tint(.primary)
        .foregroundStyle(Color(.systemBackground))
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent).id("done")
        } else {
            button
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .id("done")
        }
    }
}

// MARK: - ツールバーの並び

/// 右上に「グループ」と、少し離した「1つのボタン」を置く。iOS 26では別々のガラスになる。
struct MempToolbar<GroupContent: View, SingleContent: View>: ViewModifier {
    let showGroup: Bool
    let showSingle: Bool
    let group: GroupContent
    let single: SingleContent

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                if showGroup {
                    ToolbarItemGroup(placement: .topBarTrailing) { group }
                }
                if showGroup && showSingle {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                if showSingle {
                    ToolbarItem(placement: .topBarTrailing) { single }
                }
            }
        } else {
            content.toolbar {
                if showGroup {
                    ToolbarItemGroup(placement: .topBarTrailing) { group }
                }
                if showSingle {
                    ToolbarItem(placement: .topBarTrailing) { single }
                }
            }
        }
    }
}

// MARK: - 部品

/// 右下の新規メモボタン。長押しで新規フォルダ。
struct MempFAB: View {
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        Image(systemName: "square.and.pencil")
            .font(.system(size: 25, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 66, height: 66)
            .modifier(MempFABBackground())
            .contentShape(Circle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onTap()
            }
            .onLongPressGesture(minimumDuration: 0.45) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onLongPress()
            }
            .padding(.trailing, 20)
            .padding(.bottom, 20)
            .accessibilityElement()
            .accessibilityLabel("新規メモ")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityAction(named: "新規フォルダ") { onLongPress() }
    }
}

/// iOS 26ではLiquid Glass（紺色）、それより前は紺の円。
private struct MempFABBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(.mempNavy).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(Color.mempNavy))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
    }
}

/// 赤いアイコンの「削除」。メニューでもアイコンまで赤くする。
struct MempDeleteLabel: View {
    var title = "削除"

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if let image = UIImage(systemName: "trash.fill")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal) {
                Image(uiImage: image)
            } else {
                Image(systemName: "trash.fill")
            }
        }
    }
}

/// 画面の中に置く検索欄
struct MempSearchField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("メモを検索", text: $text)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("検索語を消去")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { focused = true }
    }
}

struct MempFolderLabel: View {
    let folder: MempFolder
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.title3)
                .foregroundStyle(folder.color.color)
            Text(folder.name)
                .lineLimit(1)
            if folder.pinned {
                Image(systemName: "pin.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 8)
            Text("\(count)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// メモの最上部を小さく見せるサムネイル。
struct MempThumbnail: View {
    let note: MempNote
    var fontSize: CGFloat = 7

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: fontSize * 1.7, style: .continuous)
        shape
            .fill(Color(.secondarySystemGroupedBackground))
            .overlay(alignment: .topLeading) {
                if note.locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: fontSize * 3.4))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: fontSize * 0.3) {
                        Text(note.title)
                            .font(.system(size: fontSize * 1.35, weight: .bold))
                        Text(note.bodyPreview)
                            .font(.system(size: fontSize))
                    }
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .padding(fontSize * 1.2)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

/// グリッドの1マス：サムネイルと、その下にタイトル（太字）と更新日時（薄く）を中央寄せ。
struct MempNoteCard: View {
    let note: MempNote
    /// nil = 選択中ではない
    let selected: Bool?

    var body: some View {
        VStack(spacing: 5) {
            MempThumbnail(note: note)
                .aspectRatio(0.78, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if note.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let selected {
                        MempCheckCircle(selected: selected)
                            .padding(6)
                    }
                }
            Text(note.title)
                .font(.footnote.weight(.bold))
                .lineLimit(1)
            Text(MempDate.full(note.modified))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .multilineTextAlignment(.center)
        .contentShape(Rectangle())
    }
}

/// リスト表示の1行：左にタイトル（太字）と2行目（薄く）、右上に更新日時、右端に矢印。
struct MempNoteRow: View {
    let note: MempNote
    let selected: Bool?

    var body: some View {
        HStack(spacing: 12) {
            if let selected {
                MempCheckCircle(selected: selected)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if note.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Text(note.title)
                        .font(.body.weight(.bold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(MempDate.short(note.modified))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(note.locked ? "ロック中" : note.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

struct MempCheckCircle: View {
    let selected: Bool

    var body: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .symbolRenderingMode(.palette)
            .foregroundStyle(selected ? Color(.systemBackground) : Color.secondary, selected ? Color.primary : Color.clear)
            .background(Circle().fill(.background).padding(2))
    }
}

/// 長押ししたときに広がるプレビュー。
struct MempNotePreview: View {
    let note: MempNote

    var body: some View {
        MempThumbnail(note: note, fontSize: 14)
            .frame(width: 300, height: 400)
    }
}

// MARK: - フォルダの作成・編集

enum MempFolderEditTarget: Identifiable, Hashable {
    case new
    case edit(UUID)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let id): return id.uuidString
        }
    }
}

struct MempFolderEditor: View {
    let target: MempFolderEditTarget

    @ObservedObject private var store = MempStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color: MempFolderColor = .navy
    @FocusState private var focused: Bool

    private var isNew: Bool { target == .new }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill")
                            .font(.title2)
                            .foregroundStyle(color.color)
                        TextField("フォルダ名", text: $name)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(save)
                    }
                }
                Section("色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                        ForEach(MempFolderColor.allCases) { c in
                            Button { color = c } label: {
                                Circle()
                                    .fill(c.color)
                                    .frame(width: 36, height: 36)
                                    .overlay {
                                        if c == color {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(c.rawValue)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle(isNew ? "新規フォルダ" : "フォルダを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isNew ? "作成" : "保存", systemImage: "checkmark", action: save)
                        .disabled(trimmed.isEmpty)
                }
            }
            .onAppear {
                if case .edit(let id) = target, let folder = store.folder(id) {
                    name = folder.name
                    color = folder.color
                }
                focused = true
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        switch target {
        case .new:
            store.addFolder(name: trimmed, color: color)
        case .edit(let id):
            store.updateFolder(id) {
                $0.name = trimmed
                $0.color = color
            }
        }
        dismiss()
    }
}

// MARK: - フォルダを移動

struct MempMoveRequest: Identifiable {
    let id = UUID()
    let notes: Set<UUID>
}

struct MempMoveSheet: View {
    let request: MempMoveRequest
    var onDone: () -> Void = {}

    @ObservedObject private var store = MempStore.shared
    @Environment(\.dismiss) private var dismiss

    /// 1件だけ動かすときの今のフォルダ
    private var current: UUID?? {
        guard request.notes.count == 1, let id = request.notes.first, let note = store.note(id) else { return nil }
        return .some(note.folderID)
    }

    var body: some View {
        NavigationStack {
            List {
                row(name: "フォルダなし", symbol: "tray.fill", color: .secondary, folderID: nil)
                ForEach(store.sortedFolders) { folder in
                    row(name: folder.name, symbol: "folder.fill", color: folder.color.color, folderID: folder.id)
                }
            }
            .navigationTitle("フォルダを移動")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(name: String, symbol: String, color: Color, folderID: UUID?) -> some View {
        Button {
            store.move(request.notes, to: folderID)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onDone()
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(color)
                Text(name)
                    .foregroundStyle(.primary)
                Spacer()
                if let current, current == folderID {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - ウィジェット

/// ウィジェットタブ用：最近のメモを3件。
struct MempWidget: View {
    @ObservedObject private var store = MempStore.shared

    var body: some View {
        let recent = store.notes.sorted { $0.modified > $1.modified }.prefix(3)
        if recent.isEmpty {
            Text("まだメモがありません")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                ForEach(Array(recent)) { note in
                    HStack {
                        Text(note.locked ? "🔒 " + note.title : note.title)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Spacer()
                        Text(MempDate.short(note.modified))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
