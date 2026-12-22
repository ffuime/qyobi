import SwiftUI

/// Wisheep：ほしいものリスト。タブは「ウィッシュ」「購入済み」。
/// 右上に並び替え・検索・その他、右下の＋で追加する。
struct WisheepView: View {
    @ObservedObject private var store = WisheepStore.shared
    @AppStorage("wisheep.layout") private var layout = WisheepLayout.grid
    @AppStorage("wisheep.imageSize") private var imageSize = WisheepImageSize.medium
    @AppStorage("wisheep.sort.wish") private var wishSort = WisheepSort.priorityHigh
    @AppStorage("wisheep.sort.purchased") private var purchasedSort = WisheepSort.purchasedNewest

    @State private var tab = WisheepTab.wish
    @State private var filter = WisheepFilter()
    @State private var opened: UUID?
    @State private var editing: WisheepEditTarget?
    @State private var deleting: WisheepItem?
    @State private var showSearch = false
    @State private var showFilter = false
    @State private var showCategories = false

    var body: some View {
        TabView(selection: $tab) {
            Tab(value: WisheepTab.wish) {
                shelf(.wish, sort: wishSort)
                    .overlay(alignment: .bottomTrailing) { fab }
            } label: {
                tabLabel("ウィッシュ", symbol: "sparkles.2", for: .wish)
            }
            Tab(value: WisheepTab.purchased) {
                shelf(.purchased, sort: purchasedSort)
            } label: {
                tabLabel("購入済み", symbol: "handbag.fill", for: .purchased)
            }
        }
        // 選んでいるタブは黒（ダークでは白）
        .tint(.primary)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                sortMenu
                Button("検索", systemImage: "magnifyingglass") { showSearch = true }
                moreMenu
            }
        }
        .navigationDestination(item: $opened) { id in
            WisheepDetail(id: id)
        }
        .sheet(item: $editing) { target in
            WisheepEditor(target: target)
        }
        .sheet(isPresented: $showSearch) {
            WisheepSearchSheet()
        }
        .sheet(isPresented: $showFilter) {
            WisheepFilterSheet(filter: $filter)
        }
        .sheet(isPresented: $showCategories) {
            WisheepCategoriesSheet()
        }
        .wisheepDeleteAlert(item: $deleting) { item in
            withAnimation { store.delete(item.id) }
        }
        .qyobiHaptic(.selection, trigger: tab)
        .onChange(of: store.categories) { _, categories in
            // 消したカテゴリでしぼりこんだままにしない
            let ids = Set(categories.map(\.id))
            filter.categories = filter.categories.filter { id in
                guard let id else { return true }
                return ids.contains(id)
            }
        }
    }

    private func shelf(_ tab: WisheepTab, sort: WisheepSort) -> some View {
        WisheepShelf(
            tab: tab,
            groups: store.groups(in: tab, sort: sort, filter: filter),
            layout: layout,
            imageSize: imageSize,
            isFiltered: filter.isActive,
            onOpen: { opened = $0.id },
            onEdit: { editing = .edit($0.id) },
            onDelete: { deleting = $0 },
            onClearFilter: { withAnimation { filter = WisheepFilter() } }
        )
        .background { WisheepTabBarColors() }
    }

    // MARK: タブ

    /// 選んでいないタブは灰色。iOS 26はタブの色の指定を見ないことがあるので、アイコンは灰色の画像で渡す。
    private func tabLabel(_ title: String, symbol: String, for value: WisheepTab) -> some View {
        Label {
            Text(title)
        } icon: {
            tabIcon(symbol, selected: tab == value)
        }
    }

    private func tabIcon(_ symbol: String, selected: Bool) -> Image {
        let configuration = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium, scale: .large)
        guard let image = UIImage(systemName: symbol, withConfiguration: configuration) else {
            return Image(systemName: symbol)
        }
        return Image(uiImage: selected
            ? image.withRenderingMode(.alwaysTemplate)
            : image.withTintColor(.systemGray, renderingMode: .alwaysOriginal))
    }

    // MARK: ツールバー

    private var sortMenu: some View {
        Menu {
            Picker("並び替え", selection: tab == .wish ? $wishSort : $purchasedSort) {
                ForEach(WisheepSort.options(for: tab)) { sort in
                    Text(sort.label).tag(sort)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("並び替え", systemImage: "arrow.up.arrow.down")
        }
    }

    private var moreMenu: some View {
        Menu {
            Picker("表示", selection: $layout.animation(.snappy)) {
                Label("グリッド", systemImage: "square.grid.2x2").tag(WisheepLayout.grid)
                Label("リスト", systemImage: "list.bullet").tag(WisheepLayout.list)
            }
            .pickerStyle(.inline)
            Picker(selection: $imageSize.animation(.snappy)) {
                ForEach(WisheepImageSize.allCases) { size in
                    Text(size.label).tag(size)
                }
            } label: {
                Label("画像表示サイズ", systemImage: "photo")
            }
            .pickerStyle(.menu)
            Section {
                Button("しぼりこみ", systemImage: "line.3.horizontal.decrease") { showFilter = true }
                if filter.isActive {
                    Button("しぼりこみを解除", systemImage: "xmark.circle") {
                        withAnimation { filter = WisheepFilter() }
                    }
                }
            }
            Section {
                Button("カテゴリを管理", systemImage: "tag") { showCategories = true }
            }
        } label: {
            // しぼりこんでいる間は塗りのアイコンにして気づけるようにする
            Label("その他", systemImage: filter.isActive ? "ellipsis.circle.fill" : "ellipsis")
        }
    }

    private var fab: some View {
        Button { editing = .new } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                // 白黒のボタン：ライトは黒地に白、ダークは白地に黒
                .foregroundStyle(Color(.systemBackground))
                .frame(width: 62, height: 62)
                .modifier(WisheepFABBackground())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .accessibilityLabel("ほしいものを追加")
    }
}

/// iOS 26ではLiquid Glass、それより前は塗りの円。
private struct WisheepFABBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(.primary).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(Color.primary))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
    }
}

/// このTabViewのタブバーだけ、選んでいないタブを灰色にする（ほかのアプリのタブは変えない）。
private struct WisheepTabBarColors: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.apply()
    }

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            guard window != nil else { return }
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UITabBarController {
                    style(controller.tabBar)
                    return
                }
                responder = current.next
            }
        }

        private func style(_ bar: UITabBar) {
            guard bar.unselectedItemTintColor != UIColor.systemGray else { return }
            bar.unselectedItemTintColor = .systemGray
            let edge = UITabBarAppearance()
            edge.configureWithTransparentBackground()
            bar.standardAppearance = colored(bar.standardAppearance)
            bar.scrollEdgeAppearance = colored(bar.scrollEdgeAppearance ?? edge)
        }

        private func colored(_ base: UITabBarAppearance) -> UITabBarAppearance {
            let appearance = UITabBarAppearance(barAppearance: base)
            let item = UITabBarItemAppearance()
            item.normal.iconColor = .systemGray
            item.normal.titleTextAttributes = [.foregroundColor: UIColor.systemGray]
            item.selected.iconColor = .label
            item.selected.titleTextAttributes = [.foregroundColor: UIColor.label]
            appearance.stackedLayoutAppearance = item
            appearance.inlineLayoutAppearance = item
            appearance.compactInlineLayoutAppearance = item
            return appearance
        }
    }
}

// MARK: - 一覧

struct WisheepShelf: View {
    let tab: WisheepTab
    let groups: [WisheepGroup]
    let layout: WisheepLayout
    let imageSize: WisheepImageSize
    let isFiltered: Bool
    let onOpen: (WisheepItem) -> Void
    let onEdit: (WisheepItem) -> Void
    let onDelete: (WisheepItem) -> Void
    let onClearFilter: () -> Void

    var body: some View {
        if groups.isEmpty {
            empty
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if layout == .grid {
            grid
        } else {
            list
        }
    }

    @ViewBuilder
    private var empty: some View {
        if isFiltered {
            ContentUnavailableView {
                Label("あてはまるものがありません", systemImage: "line.3.horizontal.decrease")
            } actions: {
                Button("しぼりこみを解除", action: onClearFilter)
            }
        } else if tab == .wish {
            ContentUnavailableView(
                "ほしいものがありません",
                systemImage: "sparkles.2",
                description: Text("右下のボタンで追加できます。")
            )
        } else {
            ContentUnavailableView(
                "購入済みのものがありません",
                systemImage: "handbag.fill",
                description: Text("ほしいものを開いて、右上のボタンで購入済みにできます。")
            )
        }
    }

    // MARK: グリッド

    private var grid: some View {
        let spacing: CGFloat = imageSize == .small ? 10 : 16
        let column = GridItem(.flexible(), spacing: spacing, alignment: .top)
        return ScrollView {
            LazyVGrid(columns: Array(repeating: column, count: imageSize.columns), alignment: .leading, spacing: 24) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items) { item in
                            WisheepCard(item: item, imageSize: imageSize, onOpen: { onOpen(item) }) {
                                menu(item)
                            }
                        }
                    } header: {
                        if let title = group.title {
                            Text(title)
                                .font(.title3.bold())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        // 最後のものが＋ボタンに隠れないように
        .contentMargins(.bottom, 96, for: .scrollContent)
    }

    // MARK: リスト

    private var list: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.items) { item in
                        Button { onOpen(item) } label: {
                            WisheepRow(item: item, side: imageSize.rowSide)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(item) }
                        .swipeActions(edge: .leading) {
                            Button("編集", systemImage: "pencil") { onEdit(item) }
                                .tint(.blue)
                        }
                        .swipeActions(edge: .trailing) {
                            // 確認してから消すので、行がすぐ消える destructive にはしない
                            Button("削除", systemImage: "trash.fill") { onDelete(item) }
                                .tint(.red)
                        }
                    }
                } header: {
                    if let title = group.title { Text(title) }
                }
            }
        }
        .listStyle(.plain)
        .contentMargins(.bottom, 96, for: .scrollContent)
    }

    @ViewBuilder
    private func menu(_ item: WisheepItem) -> some View {
        Button("編集", systemImage: "pencil") { onEdit(item) }
        Button(role: .destructive) { onDelete(item) } label: { WisheepDeleteLabel() }
    }
}

/// グリッドの1つ。長押しはどこでも効くが、持ち上がるのは画像だけ。
struct WisheepCard<MenuContent: View>: View {
    let item: WisheepItem
    let imageSize: WisheepImageSize
    let onOpen: () -> Void
    @ViewBuilder let menu: () -> MenuContent
    @ObservedObject private var store = WisheepStore.shared

    private static var radius: CGFloat { 18 }

    var body: some View {
        let small = imageSize == .small
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 6) {
                WisheepSquareImage(name: item.imageName)
                    .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .padding(.bottom, 2)
                Text(item.name)
                    .font(small ? .footnote.bold() : .body.bold())
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    WisheepPriorityBadge(priority: item.priority, size: small ? 18 : 22)
                    if let category = store.categoryName(item.categoryID) {
                        Text(category)
                            .foregroundStyle(Color.primary)
                    }
                    Spacer(minLength: 0)
                    if let price = item.priceText {
                        Text(price)
                            .foregroundStyle(.secondary)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                }
                .font(small ? .caption2 : .subheadline)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Menu(content: menu) {
                Image(systemName: "ellipsis")
                    .font(.system(size: small ? 12 : 15, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .frame(width: small ? 26 : 32, height: small ? 26 : 32)
                    .background(.regularMaterial, in: Circle())
                    .padding(small ? 5 : 8)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("メニュー")
        }
        .contentShape(.contextMenuPreview, WisheepTopSquare(radius: Self.radius))
        .contextMenu(menuItems: menu)
    }
}

/// 上の正方形（画像のところ）だけの形
private struct WisheepTopSquare: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .path(in: CGRect(x: rect.minX, y: rect.minY, width: side, height: side))
    }
}

/// リストの1行
struct WisheepRow: View {
    let item: WisheepItem
    let side: CGFloat
    @ObservedObject private var store = WisheepStore.shared

    var body: some View {
        HStack(spacing: 14) {
            WisheepSquareImage(name: item.imageName)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: side * 0.18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: side * 0.18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.body.bold())
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if let price = item.priceText { Text(price).layoutPriority(1) }
                    if let category = store.categoryName(item.categoryID) { Text(category) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            WisheepPriorityBadge(priority: item.priority, size: 24)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - 部品

/// 優先度の円。プラスは赤、0は薄い赤、マイナスは灰色。
struct WisheepPriorityBadge: View {
    let priority: Int
    var size: CGFloat = 22

    var body: some View {
        Text("\(priority)")
            .font(.system(size: size * 0.55, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(priority == 0 ? Color.red : Color.white)
            .frame(width: size, height: size)
            .background(Circle().fill(background))
            .fixedSize()
            .accessibilityLabel("優先度 \(priority)")
    }

    private var background: Color {
        if priority > 0 { return .red }
        return priority == 0 ? Color.red.opacity(0.2) : Color(.systemGray)
    }
}

/// 1:1の画像。はみ出すところは切り取る。ないときは薄い灰色。
struct WisheepSquareImage: View {
    let name: String?
    @State private var loaded: UIImage?

    var body: some View {
        WisheepSquare(image: name.flatMap { WisheepImages.cached($0) ?? loaded })
            .task(id: name) {
                loaded = nil
                if let name { loaded = await WisheepImages.load(name) }
            }
    }
}

struct WisheepSquare: View {
    let image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                } else {
                    GeometryReader { geo in
                        Image(systemName: "sparkles.2")
                            .font(.system(size: geo.size.width * 0.28))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .clipped()
    }
}

/// 「削除」。アイコンまで赤。
struct WisheepDeleteLabel: View {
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

extension View {
    /// 削除の確認のダイアログ
    func wisheepDeleteAlert(item: Binding<WisheepItem?>, onDelete: @escaping (WisheepItem) -> Void) -> some View {
        alert(
            "「\(item.wrappedValue?.name ?? "")」を削除しますか？",
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            presenting: item.wrappedValue
        ) { target in
            Button("キャンセル", role: .cancel) {}
            Button("削除", role: .destructive) { onDelete(target) }
        } message: { _ in
            Text("この操作は取り消せません。")
        }
    }

    /// 黒背景（ダークでは白背景）のツールバーボタン
    @ViewBuilder
    func wisheepProminent() -> some View {
        let button = tint(.primary)
            .foregroundStyle(Color(.systemBackground))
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
