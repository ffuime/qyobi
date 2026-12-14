import SwiftUI

/// Kono：シンプルなToDo。上にカテゴリのタブ、下にToDoがそのまま並ぶ。
/// 右下のボタンで実行済みのシートを開く。
struct KonoView: View {
    @ObservedObject private var store = KonoStore.shared
    @State private var selection = KonoFilter.all
    @State private var categoryEditor: KonoCategoryTarget?
    @State private var deletingCategory: KonoCategory?
    @State private var showFinished = false

    static let stripHeight: CGFloat = 48

    var body: some View {
        // ナビゲーションバーは出さず（RootNavigator）、タブは画面の一番上から出す。
        // リストはタブの後ろまでスクロールし、タブの背景（ぼかし＋白から透明へのグラデーション）に透ける。
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            ZStack(alignment: .top) {
                // 左右のスワイプでもタブが切り替わる（行の上のスワイプは削除・移動）
                TabView(selection: $selection) {
                    ForEach(store.filters, id: \.self) { filter in
                        KonoPage(filter: filter, finished: false, topInset: top + Self.stripHeight)
                            .tag(filter)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea(.container, edges: .top)

                KonoTabStrip(
                    selection: $selection,
                    count: { store.openCount($0) },
                    onAdd: { categoryEditor = .new },
                    onEdit: { categoryEditor = .edit($0) },
                    onDelete: { deletingCategory = $0 }
                )
                .frame(height: Self.stripHeight)
                .padding(.top, top)
                .background {
                    KonoStripBackground()
                        .padding(.bottom, -28)
                }
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .overlay(alignment: .bottomTrailing) { fab }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $categoryEditor) { target in
            KonoCategoryEditor(target: target)
        }
        .sheet(isPresented: $showFinished) {
            KonoFinishedSheet()
        }
        .alert(
            "「\(deletingCategory?.name ?? "")」を削除しますか？",
            isPresented: Binding(get: { deletingCategory != nil }, set: { if !$0 { deletingCategory = nil } })
        ) {
            Button("キャンセル", role: .cancel) { deletingCategory = nil }
            Button("削除", role: .destructive) {
                if let category = deletingCategory {
                    if selection == .category(category.id) { selection = .all }
                    store.deleteCategory(category.id)
                }
                deletingCategory = nil
            }
        } message: {
            Text("中のToDoはカテゴリなしになります。")
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// 実行済みを開くボタン
    private var fab: some View {
        Button { showFinished = true } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
                .modifier(KonoFABBackground())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .accessibilityLabel("実行済み")
    }
}

/// iOS 26ではLiquid Glass、それより前は塗りの円。
private struct KonoFABBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(.kono).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(Color.kono))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
    }
}

// MARK: - タブ

/// カテゴリのタブ。名前とToDoの数。横にスクロールでき、右端に＋。
struct KonoTabStrip: View {
    @ObservedObject private var store = KonoStore.shared
    @Binding var selection: KonoFilter
    let count: (KonoFilter) -> Int
    var onAdd: (() -> Void)?
    var onEdit: ((KonoCategory) -> Void)?
    var onDelete: ((KonoCategory) -> Void)?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    ForEach(store.filters, id: \.self) { filter in
                        tab(filter)
                            .id(filter)
                    }
                    if let onAdd {
                        Button(action: onAdd) {
                            Image(systemName: "plus")
                                .font(.headline)
                                .foregroundStyle(Color.kono)
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("カテゴリを追加")
                    }
                }
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection) { _, value in
                withAnimation(.snappy) { proxy.scrollTo(value, anchor: .center) }
            }
        }
    }

    private func tab(_ filter: KonoFilter) -> some View {
        let color = store.color(of: filter)
        let selected = selection == filter
        return Button {
            withAnimation(.snappy) { selection = filter }
        } label: {
            HStack(spacing: 6) {
                Text(store.name(of: filter))
                    .font(.headline)
                    .foregroundStyle(color)
                Text("\(count(filter))")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(color))
                    .contentTransition(.numericText())
            }
            .opacity(selected ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if case .category(let id) = filter, let category = store.category(id) {
                if let onEdit {
                    Button("編集", systemImage: "pencil") { onEdit(category) }
                }
                if let onDelete {
                    Button(role: .destructive) { onDelete(category) } label: {
                        KonoDeleteLabel()
                    }
                }
            }
        }
    }
}

/// 長押しメニューの「削除」。アイコンまで赤。
struct KonoDeleteLabel: View {
    var body: some View {
        Label {
            Text("削除")
        } icon: {
            Image(systemName: "trash.fill")
                .foregroundStyle(.red)
        }
        .foregroundStyle(.red)
        .tint(.red)
    }
}

/// タブの背景。上ほど白く、下へいくほど透明になり、後ろのリストはぼける。
struct KonoStripBackground: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.55),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            LinearGradient(
                colors: [Color(.systemBackground).opacity(0.9), Color(.systemBackground).opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - ToDoのリスト

/// 1つのタブの中身。finished が true なら実行済みの一覧。
struct KonoPage: View {
    let filter: KonoFilter
    let finished: Bool
    /// 上のタブの後ろにくるぶんの余白
    var topInset: CGFloat = 0
    @ObservedObject private var store = KonoStore.shared
    @FocusState private var focus: UUID?
    @State private var moving: KonoTodo?

    var body: some View {
        let items = finished ? store.finished(in: filter) : store.open(in: filter)
        GeometryReader { geo in
            ScrollViewReader { proxy in
                List {
                    ForEach(items) { todo in
                        KonoRow(todo: todo, finished: finished, focus: $focus)
                            .id(todo.id)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    withAnimation { store.delete(todo.id) }
                                } label: {
                                    Label("削除", systemImage: "trash.fill")
                                }
                                .tint(.red)
                            }
                            .swipeActions(edge: .leading) {
                                if !finished {
                                    Button { moving = todo } label: {
                                        Label("移動", systemImage: "folder")
                                    }
                                    .tint(.indigo)
                                }
                            }
                            .contextMenu {
                                if !finished {
                                    moveMenu(todo)
                                }
                                Button(role: .destructive) {
                                    withAnimation { store.delete(todo.id) }
                                } label: {
                                    KonoDeleteLabel()
                                }
                            }
                    }
                    if !finished {
                        // 下の余白。スクロールしきっても画面の半分ほどが空く。タップで新しいToDo。
                        Color.clear
                            .frame(height: max(geo.size.height * 0.5, geo.size.height - topInset - CGFloat(items.count) * 40))
                            .contentShape(Rectangle())
                            .onTapGesture { addNew(proxy) }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .accessibilityLabel("ToDoを追加")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 0)
                .contentMargins(.top, topInset, for: .scrollContent)
                .scrollDismissesKeyboard(.interactively)
                .overlay {
                    if items.isEmpty {
                        Group {
                            if finished {
                                ContentUnavailableView("実行済みはありません", systemImage: "checkmark.circle")
                            } else {
                                ContentUnavailableView(
                                    "ToDoはありません",
                                    systemImage: "checklist",
                                    description: Text("画面をタップして追加できます。")
                                )
                            }
                        }
                        .padding(.top, topInset)
                        // 下の余白のタップ（追加）をふさがない
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .onChange(of: focus) { old, _ in
            // 空のまま編集を終えたToDoは消す
            if let old { withAnimation { store.removeIfEmpty(old) } }
        }
        .sheet(item: $moving) { todo in
            KonoMoveSheet(todo: todo)
        }
    }

    @ViewBuilder
    private func moveMenu(_ todo: KonoTodo) -> some View {
        Menu("カテゴリを移動", systemImage: "folder") {
            Button {
                store.move(todo.id, to: nil)
            } label: {
                if todo.categoryID == nil {
                    Label("カテゴリなし", systemImage: "checkmark")
                } else {
                    Text("カテゴリなし")
                }
            }
            ForEach(store.categories) { category in
                Button {
                    store.move(todo.id, to: category.id)
                } label: {
                    if todo.categoryID == category.id {
                        Label(category.name, systemImage: "checkmark")
                    } else {
                        Text(category.name)
                    }
                }
            }
        }
    }

    private func addNew(_ proxy: ScrollViewProxy) {
        // 書きかけの空のToDoがあれば、それを使う
        if let empty = store.open(in: filter).last(where: { $0.text.isEmpty && !$0.done }) {
            focus = empty.id
            return
        }
        let id = withAnimation(.snappy) { store.add(in: filter) }
        DispatchQueue.main.async {
            focus = id
            withAnimation { proxy.scrollTo(id) }
        }
    }
}

/// ToDo 1行。左に○のチェック、右に文章（折り返して全部出す）。タップでその場で編集。
struct KonoRow: View {
    let todo: KonoTodo
    let finished: Bool
    var focus: FocusState<UUID?>.Binding
    @ObservedObject private var store = KonoStore.shared
    @State private var text = ""

    private var checked: Bool { todo.done }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                focus.wrappedValue = nil
                withAnimation(.snappy) { store.toggle(todo.id) }
            } label: {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(checked ? Color.kono : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(text.isEmpty && !checked)
            .sensoryFeedback(.impact(weight: .light), trigger: checked)

            TextField("ToDoを入力", text: $text, axis: .vertical)
                .focused(focus, equals: todo.id)
                // チェックしたもの（3秒間残っているあいだも）と実行済みの一覧では編集しない
                .disabled(checked || finished)
                .foregroundStyle(checked ? Color.secondary : Color.primary)
                .overlay(alignment: .topLeading) {
                    // 文章の真ん中に引く線。左から伸びる。
                    Text(text)
                        .foregroundStyle(.clear)
                        .strikethrough(true, color: .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .scaleEffect(x: checked ? 1 : 0, anchor: .leading)
                        }
                        .animation(.easeOut(duration: 0.35), value: checked)
                        .allowsHitTesting(false)
                }
                .animation(.easeOut(duration: 0.35), value: checked)
                .padding(.top, 1)
        }
        .padding(.vertical, 2)
        .onAppear { text = todo.text }
        .onChange(of: todo.text) { _, value in
            if value != text { text = value }
        }
        .onChange(of: text) { _, value in
            // 改行キーで編集を終える
            if value.contains("\n") {
                text = value.replacingOccurrences(of: "\n", with: "")
                focus.wrappedValue = nil
                return
            }
            store.setText(todo.id, value)
        }
    }
}

/// 右スワイプの「移動」で開く、カテゴリを選ぶシート
struct KonoMoveSheet: View {
    let todo: KonoTodo
    @ObservedObject private var store = KonoStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                row(name: "カテゴリなし", color: .secondary, id: nil)
                ForEach(store.categories) { category in
                    row(name: category.name, color: Color(konoHex: category.color), id: category.id)
                }
            }
            .navigationTitle("カテゴリを移動")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(name: String, color: Color, id: UUID?) -> some View {
        Button {
            store.move(todo.id, to: id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Circle().fill(color).frame(width: 12, height: 12)
                Text(name).foregroundStyle(.primary)
                Spacer()
                if todo.categoryID == id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.kono)
                }
            }
        }
    }
}

// MARK: - 実行済み

/// 実行済みのシート。上に同じタブ、右上ですべて削除。チェックを外せばもとに戻る。
struct KonoFinishedSheet: View {
    @ObservedObject private var store = KonoStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selection = KonoFilter.all
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                KonoTabStrip(selection: $selection, count: { store.finishedCount($0) })
                    .frame(height: KonoView.stripHeight)
                TabView(selection: $selection) {
                    ForEach(store.filters, id: \.self) { filter in
                        KonoPage(filter: filter, finished: true)
                            .tag(filter)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .navigationTitle("実行済み")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    deleteAllButton
                }
            }
            .alert("実行済みをすべて削除しますか？", isPresented: $confirmDelete) {
                Button("キャンセル", role: .cancel) {}
                Button("削除", role: .destructive) {
                    withAnimation { store.deleteFinished(in: selection) }
                }
            } message: {
                Text("「\(store.name(of: selection))」の実行済み\(store.finishedCount(selection))件を削除します。")
            }
            .sensoryFeedback(.selection, trigger: selection)
        }
    }

    /// 赤いボタン
    @ViewBuilder
    private var deleteAllButton: some View {
        let button = Button("すべて削除", systemImage: "trash.fill") { confirmDelete = true }
            .tint(.red)
            .disabled(store.finishedCount(selection) == 0)
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
        }
    }
}

// MARK: - カテゴリの追加・編集

enum KonoCategoryTarget: Identifiable, Hashable {
    case new
    case edit(KonoCategory)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let category): return category.id.uuidString
        }
    }
}

struct KonoCategoryEditor: View {
    let target: KonoCategoryTarget
    @ObservedObject private var store = KonoStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = KonoStore.brand
    @State private var loaded = false
    @FocusState private var nameFocused: Bool

    private var isNew: Bool {
        if case .new = target { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("カテゴリ名", text: $name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color(konoHex: color))
                        .focused($nameFocused)
                        .submitLabel(.done)
                }
                Section("カラー") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 14) {
                        ForEach(KonoStore.colors, id: \.self) { hex in
                            Button { color = hex } label: {
                                Circle()
                                    .fill(Color(konoHex: hex))
                                    .frame(width: 38, height: 38)
                                    .overlay {
                                        if hex == color {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(hex)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle(isNew ? "カテゴリを追加" : "カテゴリを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    saveButton
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if case .edit(let category) = target {
                    name = category.name
                    color = category.color
                } else {
                    nameFocused = true
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var saveButton: some View {
        let button = Button("保存", systemImage: "checkmark", action: save)
            .tint(.kono)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var category: KonoCategory
        if case .edit(let existing) = target {
            category = existing
        } else {
            category = KonoCategory(name: trimmed, color: color)
        }
        category.name = trimmed
        category.color = color
        store.upsert(category)
        dismiss()
    }
}

// MARK: - ウィジェット

struct KonoWidget: View {
    @ObservedObject private var store = KonoStore.shared

    var body: some View {
        let items = store.open(in: .all).filter { !$0.done && !$0.text.isEmpty }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("未完了")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(items.count)件")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
            }
            if items.isEmpty {
                Text("ToDoはありません")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items.prefix(3)) { todo in
                    HStack(spacing: 8) {
                        Image(systemName: "circle")
                            .font(.caption)
                            .foregroundStyle(Color(konoHex: store.category(todo.categoryID)?.color ?? KonoStore.brand))
                        Text(todo.text)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}
