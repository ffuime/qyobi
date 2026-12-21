import PhotosUI
import SwiftUI

/// 追加か編集か
enum WisheepEditTarget: Identifiable, Hashable {
    case new
    case edit(UUID)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let id): return id.uuidString
        }
    }
}

/// 追加・編集のシート。上のボタンからAmazon・楽天市場を開いて、商品を取り込める。
struct WisheepEditor: View {
    @ObservedObject private var store = WisheepStore.shared
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    @State private var draft: WisheepItem
    /// 新しく選んだ（取り込んだ）画像。まだ保存していない。
    @State private var newImage: UIImage?
    @State private var photo: PhotosPickerItem?
    @State private var imageTask: Task<Void, Never>?
    @State private var loadingImage = false
    @State private var shop: WisheepShop?
    @State private var addingCategory = false
    @State private var categoryName = ""

    init(target: WisheepEditTarget) {
        if case .edit(let id) = target, let item = WisheepStore.shared.item(id) {
            isNew = false
            _draft = State(initialValue: item)
        } else {
            isNew = true
            _draft = State(initialValue: WisheepItem(name: ""))
        }
    }

    private var trimmedName: String {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        shopButton(.amazon)
                        shopButton(.rakuten)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section {
                    imagePicker
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section {
                    TextField("商品名", text: $draft.name, axis: .vertical)
                        .font(.title3.bold())
                        .lineLimit(1...4)
                }

                Section {
                    WisheepPriceField(title: "価格", placeholder: "未入力", price: $draft.price)
                    categoryRow
                    HStack {
                        Text("購入先URL")
                        TextField("https://", text: $draft.url)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    Stepper(value: $draft.priority, in: WisheepItem.priorityRange) {
                        HStack {
                            Text("優先度")
                            Spacer()
                            WisheepPriorityBadge(priority: draft.priority, size: 28)
                                .padding(.trailing, 6)
                        }
                    }
                }

                Section("メモ") {
                    TextField("メモ", text: $draft.memo, axis: .vertical)
                        .lineLimit(4...)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "ほしいものを追加" : "編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存", systemImage: "checkmark", action: save)
                        .wisheepProminent()
                        .disabled(trimmedName.isEmpty || loadingImage)
                }
            }
            .alert("カテゴリを追加", isPresented: $addingCategory) {
                TextField("カテゴリ名", text: $categoryName)
                Button("キャンセル", role: .cancel) {}
                Button("追加") {
                    if let id = store.addCategory(categoryName) { draft.categoryID = id }
                }
            }
            .sheet(item: $shop) { shop in
                WisheepBrowser(shop: shop, query: trimmedName, onImport: apply)
            }
        }
        .tint(.primary)
        .qyobiHaptic(.selection, trigger: draft.priority)
        // 入力の途中で、下へのスワイプでうっかり閉じないようにする（閉じるのは左上のボタン）
        .interactiveDismissDisabled(newImage != nil || (isNew && !trimmedName.isEmpty))
        .onChange(of: photo) { _, picked in
            guard let picked else { return }
            photo = nil
            loadImage { try? await picked.loadTransferable(type: Data.self) }
        }
        .onDisappear { imageTask?.cancel() }
    }

    // MARK: 部品

    private func shopButton(_ target: WisheepShop) -> some View {
        Button { shop = target } label: {
            Text("\(target.name)から検索")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private var hasImage: Bool { newImage != nil || draft.imageName != nil }

    private var imagePicker: some View {
        PhotosPicker(selection: $photo, matching: .images) {
            Group {
                if let newImage {
                    WisheepSquare(image: newImage)
                } else {
                    WisheepSquareImage(name: draft.imageName)
                }
            }
            .frame(width: 200, height: 200)
            .overlay {
                if loadingImage {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.ultraThinMaterial)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("画像を選ぶ")
        .overlay(alignment: .topTrailing) {
            if hasImage && !loadingImage {
                Button {
                    newImage = nil
                    draft.imageName = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 30, height: 30)
                        .background(.regularMaterial, in: Circle())
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("画像を外す")
            }
        }
    }

    private var categoryRow: some View {
        HStack {
            Text("カテゴリ")
            Spacer()
            Menu {
                Picker("カテゴリ", selection: $draft.categoryID) {
                    Text("カテゴリなし").tag(UUID?.none)
                    ForEach(store.categories) { category in
                        Text(category.name).tag(UUID?.some(category.id))
                    }
                }
                .pickerStyle(.inline)
                Button("カテゴリを追加…", systemImage: "plus") {
                    categoryName = ""
                    addingCategory = true
                }
            } label: {
                HStack(spacing: 6) {
                    Text(store.categoryName(draft.categoryID) ?? "カテゴリなし")
                        .foregroundStyle(Color.primary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 動き

    /// 取り込んだ商品を入れる。読めなかった項目はもとのまま残す。
    private func apply(_ product: WisheepProduct) {
        if !product.name.isEmpty { draft.name = product.name }
        if let price = product.price { draft.price = price }
        draft.url = product.url
        guard let url = URL(string: product.image), url.scheme == "https" else { return }
        // 読み込みの間は保存できないので、長く待たせない
        let request = URLRequest(url: url, timeoutInterval: 15)
        loadImage { try? await URLSession.shared.data(for: request).0 }
    }

    private func loadImage(_ fetch: @escaping () async -> Data?) {
        imageTask?.cancel()
        loadingImage = true
        imageTask = Task { @MainActor in
            let image = await fetch().flatMap(UIImage.init(data:)).map(WisheepImages.shrink)
            guard !Task.isCancelled else { return }
            if let image { newImage = image }
            loadingImage = false
        }
    }

    private func save() {
        var item = draft
        item.name = trimmedName
        item.url = item.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let newImage, let name = WisheepImages.save(newImage) {
            item.imageName = name
        }
        withAnimation { store.upsert(item) }
        Haptics.notify(.success)
        dismiss()
    }
}
