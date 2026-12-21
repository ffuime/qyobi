import SwiftUI

/// 商品の詳細。右上に編集・削除のグループと、購入済みにする黒背景のボタン。
struct WisheepDetail: View {
    let id: UUID
    @ObservedObject private var store = WisheepStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing: WisheepEditTarget?
    @State private var deleting: WisheepItem?

    var body: some View {
        // 削除して戻る途中は商品がもうない
        let item = store.item(id)
        ScrollView {
            if let item {
                content(item)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(MempToolbar(
            showGroup: item != nil,
            showSingle: item != nil,
            group: group(item),
            single: purchaseButton(item)
        ))
        .sheet(item: $editing) { target in
            WisheepEditor(target: target)
        }
        .wisheepDeleteAlert(item: $deleting) { target in
            dismiss()
            store.delete(target.id)
        }
        .qyobiHaptic(.success, trigger: item?.purchasedAt)
    }

    private func content(_ item: WisheepItem) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            WisheepSquareImage(name: item.imageName)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }

            VStack(alignment: .leading, spacing: 8) {
                Text(item.name)
                    .font(.title2.bold())
                    .textSelection(.enabled)
                if let price = item.priceText {
                    Text(price)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                row("優先度") { WisheepPriorityBadge(priority: item.priority, size: 26) }
                Divider()
                row("カテゴリ") { Text(store.categoryName(item.categoryID) ?? "カテゴリなし") }
                if let date = item.purchasedAt {
                    Divider()
                    row("購入日") { Text(date.formatted(date: .long, time: .omitted)) }
                }
                if let link = item.link {
                    Divider()
                    row("購入先") {
                        Link(destination: link) {
                            HStack(spacing: 4) {
                                Text(link.host() ?? item.url)
                                    .lineLimit(1)
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .tint(.blue)
                    }
                }
            }

            if !item.memo.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("メモ")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(item.memo)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private func row<Value: View>(_ title: String, @ViewBuilder value: () -> Value) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            value()
        }
        .frame(minHeight: 48)
    }

    @ViewBuilder
    private func group(_ item: WisheepItem?) -> some View {
        Button("編集", systemImage: "pencil") { editing = .edit(id) }
        Button("削除", systemImage: "trash.fill") { deleting = item }
            .tint(.red)
    }

    private func purchaseButton(_ item: WisheepItem?) -> some View {
        let purchased = item?.purchasedAt != nil
        return Button(
            purchased ? "ウィッシュに戻す" : "購入済みにする",
            systemImage: purchased ? "bag.fill.badge.minus" : "bag.fill"
        ) {
            withAnimation { store.setPurchased(!purchased, for: id) }
        }
        .wisheepProminent()
    }
}

// MARK: - 検索

/// 検索のシート。ウィッシュと購入済みの両方から探す。
struct WisheepSearchSheet: View {
    @ObservedObject private var store = WisheepStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var opened: UUID?
    @State private var searching = true

    var body: some View {
        let wishes = store.search(query, in: .wish)
        let purchased = store.search(query, in: .purchased)
        NavigationStack {
            List {
                section("ウィッシュ", wishes)
                section("購入済み", purchased)
            }
            .listStyle(.plain)
            .overlay {
                if wishes.isEmpty && purchased.isEmpty {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView("商品名・メモ・カテゴリから探せます", systemImage: "magnifyingglass")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .searchable(
                text: $query,
                isPresented: $searching,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "ほしいものを検索"
            )
            .navigationTitle("検索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(item: $opened) { id in
                WisheepDetail(id: id)
            }
        }
        .tint(.primary)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [WisheepItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    Button { opened = item.id } label: {
                        WisheepRow(item: item, side: 56)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - しぼりこみ

struct WisheepFilterSheet: View {
    @Binding var filter: WisheepFilter
    @ObservedObject private var store = WisheepStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("カテゴリ") {
                    ForEach(store.categories) { category in
                        categoryRow(category.name, id: category.id)
                    }
                    categoryRow("カテゴリなし", id: nil)
                }
                Section("優先度") {
                    Stepper(value: $filter.minPriority, in: WisheepItem.priorityRange.lowerBound...filter.maxPriority) {
                        priorityLabel("下限", filter.minPriority)
                    }
                    Stepper(value: $filter.maxPriority, in: filter.minPriority...WisheepItem.priorityRange.upperBound) {
                        priorityLabel("上限", filter.maxPriority)
                    }
                }
                Section {
                    WisheepPriceField(title: "下限", placeholder: "指定なし", price: $filter.minPrice)
                    WisheepPriceField(title: "上限", placeholder: "指定なし", price: $filter.maxPrice)
                } header: {
                    Text("価格")
                } footer: {
                    Text("価格を指定すると、価格を入れていないものは表示されません。")
                }
                if filter.isActive {
                    Button("しぼりこみを解除") { filter = WisheepFilter() }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("しぼりこみ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .presentationDetents([.medium, .large])
    }

    private func categoryRow(_ name: String, id: UUID?) -> some View {
        Button {
            if filter.categories.contains(id) {
                filter.categories.remove(id)
            } else {
                filter.categories.insert(id)
            }
        } label: {
            HStack {
                Text(name).foregroundStyle(Color.primary)
                Spacer()
                if filter.categories.contains(id) {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
    }

    private func priorityLabel(_ title: String, _ priority: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            WisheepPriorityBadge(priority: priority, size: 26)
        }
    }
}

/// 「¥」の付いた数字だけの欄
struct WisheepPriceField: View {
    let title: String
    let placeholder: String
    @Binding var price: Int?

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 16)
            if price != nil { Text("¥") }
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .fixedSize()
        }
    }

    private var text: Binding<String> {
        Binding(
            get: { price.map(String.init) ?? "" },
            set: { value in
                let digits = value.filter { "0123456789".contains($0) }.prefix(9)
                price = Int(digits)
            }
        )
    }
}

// MARK: - カテゴリの管理

/// 追加・名前の変更・並べ替え・削除
struct WisheepCategoriesSheet: View {
    @ObservedObject private var store = WisheepStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var deleting: WisheepCategory?
    @FocusState private var addFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                if !store.categories.isEmpty {
                    Section {
                        ForEach(store.categories) { category in
                            WisheepCategoryRow(category: category)
                        }
                        .onMove { store.moveCategories(from: $0, to: $1) }
                        .onDelete { offsets in
                            deleting = offsets.first.map { store.categories[$0] }
                        }
                    }
                }
                Section {
                    HStack {
                        TextField("新しいカテゴリ", text: $newName)
                            .focused($addFocused)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("追加", systemImage: "plus", action: add)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            // いつも並べ替えと削除ができる状態にしておく
            .environment(\.editMode, .constant(.active))
            .navigationTitle("カテゴリを管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .alert(
                "「\(deleting?.name ?? "")」を削除しますか？",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { category in
                Button("キャンセル", role: .cancel) {}
                Button("削除", role: .destructive) {
                    withAnimation { store.deleteCategory(category.id) }
                }
            } message: { _ in
                Text("中の商品はカテゴリなしになります。")
            }
        }
        .tint(.primary)
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        withAnimation { _ = store.addCategory(newName) }
        newName = ""
        addFocused = true
    }
}

/// 名前をその場で直せる行。空のままなら元の名前に戻す。
private struct WisheepCategoryRow: View {
    let category: WisheepCategory
    @State private var name: String
    @FocusState private var focused: Bool

    init(category: WisheepCategory) {
        self.category = category
        _name = State(initialValue: category.name)
    }

    var body: some View {
        TextField("カテゴリ名", text: $name)
            .focused($focused)
            .submitLabel(.done)
            .onSubmit(commit)
            .onChange(of: focused) { _, isFocused in
                if !isFocused { commit() }
            }
            .onDisappear(perform: commit)
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            name = category.name
        } else {
            WisheepStore.shared.renameCategory(category.id, to: trimmed)
        }
    }
}
