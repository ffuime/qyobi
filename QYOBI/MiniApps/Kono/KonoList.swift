import SwiftUI

// MARK: - ToDoのリスト

/// 1つのタブの中身。finished が true なら実行済みの一覧。
/// サブタスクは親の下に字下げして並ぶ（親の右端の矢印で畳む・開く）。
struct KonoPage: View {
    let filter: KonoFilter
    let finished: Bool
    /// 上のタブの後ろにくるぶんの余白
    var topInset: CGFloat = 0
    /// 右上の「絞り込み」
    var options = KonoFilterOptions()
    @ObservedObject private var store = KonoStore.shared
    @FocusState private var focus: UUID?
    @State private var moving: KonoTodo?
    @State private var detail: KonoDetailTarget?

    var body: some View {
        let items = finished ? store.finished(in: filter) : store.open(in: filter, options: options)
        GeometryReader { geo in
            ScrollViewReader { proxy in
                List {
                    ForEach(items) { todo in
                        row(todo)
                        if !todo.collapsed {
                            ForEach(store.children(of: todo.id)) { child in
                                row(child)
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
                            } else if options.isActive {
                                ContentUnavailableView("条件に合うToDoはありません", systemImage: "line.3.horizontal.decrease.circle")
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
                .onChange(of: focus) { old, _ in
                    // 空のまま編集を終えたToDoは消す
                    if let old { withAnimation { store.removeIfEmpty(old) } }
                }
                .onChange(of: pendingChild) { _, id in
                    guard let id else { return }
                    DispatchQueue.main.async {
                        focus = id
                        withAnimation { proxy.scrollTo(id) }
                        pendingChild = nil
                    }
                }
            }
        }
        // 上の余白は topInset だけにする。ページごとに安全領域が足されて、
        // 最初のToDoの位置がタブのすぐ下になったり大きく下がったりするのを防ぐ。
        // （シートの中の一覧は topInset が 0 で、標準の余白に任せる）
        .ignoresSafeArea(.container, edges: topInset > 0 ? .top : [])
        .sheet(item: $moving) { todo in
            KonoMoveSheet(todo: todo)
        }
        .sheet(item: $detail) { target in
            KonoDetailSheet(todoID: target.id)
        }
    }

    @State private var pendingChild: UUID?

    private func row(_ todo: KonoTodo) -> some View {
        let isChild = todo.parentID != nil
        return KonoRow(todo: todo, finished: finished, focus: $focus)
            .id(todo.id)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: isChild ? 54 : 20, bottom: 4, trailing: 20))
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button {
                    withAnimation { store.delete(todo.id) }
                } label: {
                    Label("削除", systemImage: "trash.fill")
                }
                .tint(.red)
            }
            .swipeActions(edge: .leading) {
                if !finished && !isChild {
                    Button { moving = todo } label: {
                        Label("移動", systemImage: "folder")
                    }
                    .tint(.indigo)
                }
            }
            .contextMenu {
                Button("詳細設定", systemImage: "slider.horizontal.3") {
                    detail = KonoDetailTarget(id: todo.id)
                }
                if !finished && !isChild {
                    Button("サブタスクを追加", systemImage: "list.bullet.indent") {
                        let id = withAnimation(.snappy) { store.addChild(to: todo.id) }
                        pendingChild = id
                    }
                    moveMenu(todo)
                }
                Button(role: .destructive) {
                    withAnimation { store.delete(todo.id) }
                } label: {
                    KonoDeleteLabel()
                }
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

/// ToDo 1行。左に○のチェック（優先順位の色）、右に文章（折り返して全部出す）。タップでその場で編集。
/// 右に期限と緊急のアイコン、サブタスクがあれば開閉の矢印。下にメモ（左）とタグ（右）を小さく。
struct KonoRow: View {
    let todo: KonoTodo
    let finished: Bool
    var focus: FocusState<UUID?>.Binding
    @ObservedObject private var store = KonoStore.shared
    @State private var text = ""

    private var checked: Bool { todo.done }
    private var isChild: Bool { todo.parentID != nil }

    var body: some View {
        let hasChildren = !isChild && !store.children(of: todo.id).isEmpty
        HStack(alignment: .top, spacing: 10) {
            checkbox

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if !todo.priority.marks.isEmpty {
                        Text(todo.priority.marks)
                            .font((isChild ? Font.subheadline : Font.body).weight(.heavy))
                            .foregroundStyle(todo.priority.color ?? .secondary)
                            .opacity(checked ? 0.5 : 1)
                    }
                    title
                    trailing(hasChildren: hasChildren)
                }
                if !todo.memo.isEmpty || !todo.tags.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(todo.memo)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        if !todo.tags.isEmpty {
                            Text(todo.tagText)
                                .lineLimit(1)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .opacity(0.8)
                }
            }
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

    private var checkbox: some View {
        Button {
            focus.wrappedValue = nil
            withAnimation(.snappy) { store.toggle(todo.id) }
        } label: {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: isChild ? 18 : 22, weight: todo.priority == .none ? .regular : .semibold))
                .foregroundStyle(checked ? Color.kono : (todo.priority.color ?? Color.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: isChild ? 20 : 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(text.isEmpty && !checked)
        .qyobiHaptic(.impact(weight: .light), trigger: checked)
    }

    private var title: some View {
        TextField(isChild ? "サブタスク" : "ToDoを入力", text: $text, axis: .vertical)
            .font(isChild ? .subheadline : .body)
            .focused(focus, equals: todo.id)
            // チェックしたもの（3秒間残っているあいだも）と実行済みの一覧では編集しない
            .disabled(checked || finished)
            .foregroundStyle(checked ? Color.secondary : Color.primary)
            .overlay(alignment: .topLeading) {
                // 文章の真ん中に引く線。左から伸びる。
                Text(text)
                    .font(isChild ? .subheadline : .body)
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
    }

    @ViewBuilder
    private func trailing(hasChildren: Bool) -> some View {
        if todo.due != nil || todo.urgent || hasChildren {
            HStack(spacing: 6) {
                if let due = todo.dueText {
                    Text(due)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(todo.overdue ? Color.red : Color.secondary)
                }
                if todo.urgent {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.red.opacity(0.5))
                        .accessibilityLabel("緊急")
                }
                if hasChildren {
                    Button {
                        withAnimation(.snappy) { store.toggleCollapsed(todo.id) }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(todo.collapsed ? 0 : 90))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(todo.collapsed ? "サブタスクを開く" : "サブタスクを畳む")
                }
            }
            .fixedSize()
        }
    }
}
