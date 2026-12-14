import SwiftUI

/// Kono：シンプルなToDo。上にカテゴリのタブ、下にToDoがそのまま並ぶ。
/// 右下のボタンで実行済みのシートを開く。
struct KonoView: View {
    @ObservedObject private var store = KonoStore.shared
    @State private var selection = KonoFilter.all
    @State private var categoryEditor: KonoCategoryTarget?
    @State private var deletingCategory: KonoCategory?
    @State private var showFinished = false
    @State private var showSearch = false
    @State private var options = KonoFilterOptions()

    static let stripHeight: CGFloat = 48

    var body: some View {
        // タブはナビゲーションバーのすぐ下。リストはタブとバーの後ろまでスクロールし、
        // タブの背景（ぼかし＋白から透明へのグラデーション）に透ける。
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            ZStack(alignment: .top) {
                // 左右のスワイプでもタブが切り替わる（行の上のスワイプは削除・移動）
                TabView(selection: $selection) {
                    ForEach(store.filters, id: \.self) { filter in
                        KonoPage(filter: filter, finished: false, topInset: top + Self.stripHeight, options: options)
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
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("検索", systemImage: "magnifyingglass") { showSearch = true }
                filterMenu
            }
        }
        .sheet(isPresented: $showSearch) {
            KonoSearchSheet()
        }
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

    /// 絞り込み：タグ・優先順位・緊急・期限。いくつでも同時に選べる。
    private var filterMenu: some View {
        Menu {
            let tags = store.allTags
            if !tags.isEmpty {
                Section("タグ") {
                    ForEach(tags, id: \.self) { tag in
                        Toggle("#" + tag, isOn: member(tag, \.tags))
                    }
                }
            }
            Section("優先順位") {
                ForEach(KonoPriority.menuOrder.filter { $0 != .none }) { priority in
                    Toggle("\(priority.label)  \(priority.marks)", isOn: member(priority, \.priorities))
                }
            }
            Section {
                Toggle(isOn: $options.urgentOnly) {
                    Label("緊急のみ", systemImage: "exclamationmark.triangle.fill")
                }
            }
            Section("期限") {
                ForEach(KonoDueFilter.allCases) { due in
                    Toggle(due.label, isOn: member(due, \.due))
                }
            }
            if options.isActive {
                Section {
                    Button("絞り込みを解除", systemImage: "xmark.circle") {
                        options = KonoFilterOptions()
                    }
                }
            }
        } label: {
            Label(
                "絞り込み",
                systemImage: options.isActive
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle"
            )
        }
        .menuActionDismissBehavior(.disabled)
    }

    /// 集合に入っているかどうかの切り替え
    private func member<T: Hashable>(_ value: T, _ path: WritableKeyPath<KonoFilterOptions, Set<T>>) -> Binding<Bool> {
        Binding(
            get: { options[keyPath: path].contains(value) },
            set: { on in
                if on {
                    options[keyPath: path].insert(value)
                } else {
                    options[keyPath: path].remove(value)
                }
            }
        )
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
