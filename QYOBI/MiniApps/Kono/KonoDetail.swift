import SwiftUI

/// 詳細設定のシートを開く相手
struct KonoDetailTarget: Identifiable, Hashable {
    let id: UUID
}

// MARK: - 詳細設定

/// タイトル・メモ・期限・緊急・カテゴリ・タグ・サブタスク・優先順位を決めるシート。
/// 右上のチェックで保存、左上の×で閉じる（保存しない）。
struct KonoDetailSheet: View {
    let todoID: UUID
    @ObservedObject private var store = KonoStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: KonoTodo
    @State private var children: [KonoTodo]
    @State private var newTag = ""
    @FocusState private var focusedChild: UUID?

    init(todoID: UUID) {
        self.todoID = todoID
        _draft = State(initialValue: KonoStore.shared.todo(todoID) ?? KonoTodo(text: ""))
        _children = State(initialValue: KonoStore.shared.children(of: todoID))
    }

    private var isChild: Bool { draft.parentID != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("タイトル", text: $draft.text, axis: .vertical)
                        .font(.headline)
                    TextField("メモ", text: $draft.memo, axis: .vertical)
                        .lineLimit(2...)
                }

                Section {
                    Toggle(isOn: hasDue.animation()) {
                        Label("期限", systemImage: "calendar")
                    }
                    if draft.due != nil {
                        DatePicker("日付", selection: dueDate, displayedComponents: .date)
                        Toggle("時刻", isOn: $draft.dueHasTime.animation())
                        if draft.dueHasTime {
                            DatePicker("時刻", selection: dueDate, displayedComponents: .hourAndMinute)
                        }
                    }
                    Toggle(isOn: $draft.urgent) {
                        Label {
                            Text("緊急")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                    }
                    Picker(selection: $draft.priority) {
                        ForEach(KonoPriority.menuOrder) { priority in
                            Text(priority.marks.isEmpty ? priority.label : "\(priority.label)  \(priority.marks)")
                                .tag(priority)
                        }
                    } label: {
                        Label("優先順位", systemImage: "flag.fill")
                    }
                    if !isChild {
                        Picker(selection: $draft.categoryID) {
                            Text("カテゴリなし").tag(UUID?.none)
                            ForEach(store.categories) { category in
                                Text(category.name).tag(Optional(category.id))
                            }
                        } label: {
                            Label("カテゴリ", systemImage: "folder")
                        }
                    }
                }

                Section("タグ") {
                    if !draft.tags.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(draft.tags, id: \.self) { tag in
                                    Button {
                                        withAnimation { draft.tags.removeAll { $0 == tag } }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text("#" + tag)
                                            Image(systemName: "xmark")
                                                .font(.caption2.weight(.bold))
                                        }
                                        .font(.subheadline)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.kono.opacity(0.14), in: Capsule())
                                        .foregroundStyle(Color.kono)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("タグ \(tag) を外す")
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    HStack {
                        TextField("タグを追加", text: $newTag)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit(addTag)
                        let unused = store.allTags.filter { !draft.tags.contains($0) }
                        if !unused.isEmpty {
                            Menu {
                                ForEach(unused, id: \.self) { tag in
                                    Button("#" + tag) { withAnimation { draft.tags.append(tag) } }
                                }
                            } label: {
                                Image(systemName: "number")
                            }
                            .accessibilityLabel("使ったタグから選ぶ")
                        }
                    }
                }

                if !isChild {
                    Section("サブタスク") {
                        ForEach($children) { $child in
                            HStack(spacing: 10) {
                                Button {
                                    child.done.toggle()
                                    child.doneAt = child.done ? Date() : nil
                                } label: {
                                    Image(systemName: child.done ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20))
                                        .foregroundStyle(child.done ? Color.kono : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                TextField("サブタスク", text: $child.text, axis: .vertical)
                                    .focused($focusedChild, equals: child.id)
                                    .strikethrough(child.done, color: .secondary)
                                    .foregroundStyle(child.done ? Color.secondary : Color.primary)
                            }
                        }
                        .onDelete { children.remove(atOffsets: $0) }
                        Button {
                            let child = KonoTodo(text: "", categoryID: draft.categoryID, parentID: draft.id)
                            children.append(child)
                            focusedChild = child.id
                        } label: {
                            Label("サブタスクを追加", systemImage: "plus")
                        }
                    }
                }
            }
            .navigationTitle("詳細設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    saveButton
                }
            }
        }
    }

    private var hasDue: Binding<Bool> {
        Binding(
            get: { draft.due != nil },
            set: { on in
                if on {
                    draft.due = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
                } else {
                    draft.due = nil
                    draft.dueHasTime = false
                }
            }
        )
    }

    private var dueDate: Binding<Date> {
        Binding(get: { draft.due ?? Date() }, set: { draft.due = $0 })
    }

    private func addTag() {
        let tag = newTag
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        newTag = ""
        guard !tag.isEmpty, !draft.tags.contains(tag) else { return }
        withAnimation { draft.tags.append(tag) }
    }

    @ViewBuilder
    private var saveButton: some View {
        let button = Button("保存", systemImage: "checkmark", action: save)
            .tint(.kono)
            .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
        addTag()
        draft.text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isChild {
            store.update(draft)
        } else {
            store.save(draft, children: children)
        }
        dismiss()
    }
}

// MARK: - 検索

/// 右上の検索。全カテゴリのToDo・サブタスクから、タイトル・メモ・タグで探す。タップで詳細設定。
struct KonoSearchSheet: View {
    @ObservedObject private var store = KonoStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var detail: KonoDetailTarget?
    @FocusState private var searchFocused: Bool

    var body: some View {
        let results = store.search(query)
        NavigationStack {
            List(results) { todo in
                HStack(alignment: .top, spacing: 10) {
                    Button {
                        withAnimation(.snappy) { store.toggle(todo.id) }
                    } label: {
                        Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(todo.done ? Color.kono : (todo.priority.color ?? Color.secondary))
                    }
                    .buttonStyle(.borderless)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(todo.text)
                                .strikethrough(todo.done, color: .secondary)
                                .foregroundStyle(todo.done ? Color.secondary : Color.primary)
                            Spacer(minLength: 8)
                            if let due = todo.dueText {
                                Text(due)
                                    .font(.caption)
                                    .foregroundStyle(todo.overdue ? Color.red : Color.secondary)
                            }
                        }
                        Text(place(of: todo))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { detail = KonoDetailTarget(id: todo.id) }
                }
            }
            .listStyle(.plain)
            .overlay {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView("ToDoを検索", systemImage: "magnifyingglass", description: Text("タイトル・メモ・タグから探します。"))
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "ToDo・メモ・タグ")
            .searchFocused($searchFocused)
            .navigationTitle("検索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .onAppear { searchFocused = true }
            .sheet(item: $detail) { target in
                KonoDetailSheet(todoID: target.id)
            }
        }
    }

    /// 「カテゴリ名」、サブタスクなら「親のタイトル › サブタスク」
    private func place(of todo: KonoTodo) -> String {
        var parts: [String] = []
        parts.append(store.category(todo.categoryID)?.name ?? "カテゴリなし")
        if let parentID = todo.parentID, let parent = store.todo(parentID) {
            parts.append(parent.text)
        }
        return parts.joined(separator: " › ")
    }
}
