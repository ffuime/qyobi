import SwiftUI
import PhotosUI

/// サブスクの追加・編集シート（同じ画面を使い回す）。
struct SutionEditor: View {
    let target: SutionEditTarget

    @ObservedObject private var store = SutionStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var id = UUID()
    @State private var created = Date()
    @State private var name = ""
    @State private var icon: SutionIcon = .none
    @State private var priceText = ""
    @State private var cycle: SutionCycle = .monthly
    @State private var genre = "その他"
    @State private var renewal = Calendar.current.startOfDay(for: Date())
    @State private var trial = false
    @State private var trialEnd = Calendar.current.startOfDay(for: Date())
    @State private var memo = ""
    @State private var loaded = false

    @State private var loadingIcon = false
    @State private var photo: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var iconRoute: IconRoute?
    @State private var addingGenre = false
    @State private var newGenre = ""

    private enum IconRoute: Hashable {
        case appStore
        case symbol
    }

    private var price: Int? {
        Int(priceText.filter(\.isNumber))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && price != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                // 人気のサービスから選ぶ
                Section {
                    NavigationLink {
                        SutionCatalogView(onPick: apply)
                    } label: {
                        Label {
                            Text("人気のサービスから追加")
                                .font(.headline)
                        } icon: {
                            Image(systemName: "star.fill")
                                .foregroundStyle(.yellow)
                        }
                        .padding(.vertical, 14)
                    }
                }

                // アイコンと名前
                Section {
                    VStack(spacing: 14) {
                        iconMenu
                        TextField("サービス名", text: $name)
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)
                            .submitLabel(.done)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }

                // 金額・サイクル・ジャンル・更新日・トライアル
                Section {
                    HStack(spacing: 6) {
                        Text("¥")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("金額", text: $priceText)
                            .font(.title3.weight(.semibold))
                            .keyboardType(.numberPad)
                            .monospacedDigit()
                        Spacer(minLength: 8)
                        cycleMenu
                    }

                    HStack {
                        genreMenu
                        Spacer()
                    }

                    DatePicker("更新日", selection: $renewal, displayedComponents: .date)
                        .disabled(trial)

                    Toggle("無料トライアル中", isOn: $trial.animation())
                    if trial {
                        DatePicker("トライアル終了日", selection: $trialEnd, displayedComponents: .date)
                    }
                } footer: {
                    if trial {
                        Text("トライアルが終わる日の翌日に、最初の支払いがあります。")
                    }
                }

                // メモ
                Section("メモ") {
                    TextField("自由に書けます", text: $memo, axis: .vertical)
                        .lineLimit(3...)
                }
            }
            .navigationTitle(isNew ? "サブスクを追加" : "サブスクを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    saveButton
                }
            }
            .navigationDestination(item: $iconRoute) { route in
                switch route {
                case .appStore:
                    SutionAppSearchView(initialTerm: name) { file in
                        icon = .image(file)
                    }
                case .symbol:
                    SutionSymbolPicker(initialSymbol: currentSymbol, initialColor: currentColor) { symbol, color in
                        icon = .tinted(symbol, color)
                    }
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let file = store.storeIcon(image) {
                        icon = .image(file)
                    }
                    photo = nil
                }
            }
            .onChange(of: trial) { _, on in
                if on {
                    trialEnd = Calendar.current.date(byAdding: .day, value: -1, to: renewal) ?? renewal
                    syncRenewal()
                }
            }
            .onChange(of: trialEnd) { _, _ in
                if trial { syncRenewal() }
            }
            .alert("ジャンルを追加", isPresented: $addingGenre) {
                TextField("ジャンル名", text: $newGenre)
                Button("キャンセル", role: .cancel) { newGenre = "" }
                Button("追加") {
                    store.addGenre(newGenre)
                    let trimmed = newGenre.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { genre = trimmed }
                    newGenre = ""
                }
            }
            .onAppear(perform: load)
        }
    }

    private var isNew: Bool {
        if case .new = target { return true }
        return false
    }

    private var currentSymbol: String? {
        switch icon {
        case .symbol(let symbol), .tinted(let symbol, _): return symbol
        default: return nil
        }
    }

    private var currentColor: String? {
        if case .tinted(_, let color) = icon { return color }
        return nil
    }

    // MARK: 部品

    /// 大きめのアイコン。タップで、App Store・自分の画像・アイコンと色から選ぶ。
    private var iconMenu: some View {
        Menu {
            Button("App Storeから探す", systemImage: "app.badge") { iconRoute = .appStore }
            Button("画像を選ぶ", systemImage: "photo") { showPhotos = true }
            Button("アイコンと色を選ぶ", systemImage: "paintpalette") { iconRoute = .symbol }
            if icon != .none {
                Divider()
                Button("アイコンを外す", systemImage: "xmark.circle", role: .destructive) { icon = .none }
            }
        } label: {
            SutionIconView(icon: icon, name: name.isEmpty ? "?" : name, size: 92)
                .overlay {
                    if loadingIcon {
                        ProgressView()
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 26))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.gray)
                        .offset(x: 6, y: 6)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("アイコンを変更")
    }

    /// 請求サイクル：/月、/年、区切り線、週間・月間・年間カスタム
    private var cycleMenu: some View {
        Menu {
            Button("/月") { cycle = .monthly }
            Button("/年") { cycle = .yearly }
            Divider()
            Menu("週間カスタム") {
                ForEach(1...4, id: \.self) { n in
                    Button("\(n)週間") { cycle = SutionCycle(unit: .week, count: n) }
                }
            }
            Menu("月間カスタム") {
                ForEach(2...11, id: \.self) { n in
                    Button("\(n)ヶ月") { cycle = SutionCycle(unit: .month, count: n) }
                }
            }
            Menu("年間カスタム") {
                ForEach(2...10, id: \.self) { n in
                    Button("\(n)年") { cycle = SutionCycle(unit: .year, count: n) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(cycle.label)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
            }
            .font(.body.weight(.semibold))
        }
    }

    private var genreMenu: some View {
        Menu {
            ForEach(store.genres, id: \.self) { g in
                Button {
                    genre = g
                } label: {
                    if g == genre {
                        Label(g, systemImage: "checkmark")
                    } else {
                        Text(g)
                    }
                }
            }
            Divider()
            Button("ジャンルを追加…", systemImage: "plus") { addingGenre = true }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "tag.fill")
                    .foregroundStyle(.secondary)
                Text(genre)
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 赤い背景のチェック
    @ViewBuilder
    private var saveButton: some View {
        let button = Button("保存", systemImage: "checkmark", action: save)
            .tint(.sutionRed)
            .disabled(!canSave)
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
        }
    }

    // MARK: 動き

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard case .edit(let subID) = target, let sub = store.subscription(subID) else { return }
        id = sub.id
        created = sub.created
        name = sub.name
        icon = sub.icon
        priceText = String(sub.price)
        cycle = sub.cycle
        genre = sub.genre
        renewal = sub.renewal
        trial = sub.trial
        trialEnd = sub.trialEnd
        memo = sub.memo
    }

    private func syncRenewal() {
        renewal = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: trialEnd)) ?? trialEnd
    }

    /// 人気のサービスから選んだとき：名前・金額・サイクル・ジャンルを入れ、アイコンをApp Storeから取る
    private func apply(_ service: SutionService) {
        name = service.name
        priceText = String(service.price)
        cycle = service.cycle
        genre = service.genre
        if let term = service.appTerm {
            loadingIcon = true
            Task {
                if let app = await SutionAppStore.search(term, limit: 1).first,
                   let url = app.artwork,
                   let file = await SutionAppStore.download(url) {
                    icon = .image(file)
                } else {
                    icon = .symbol(service.symbol)
                }
                loadingIcon = false
            }
        } else {
            icon = .symbol(service.symbol)
        }
    }

    private func save() {
        guard let price else { return }
        let sub = SutionSubscription(
            id: id,
            name: name.trimmingCharacters(in: .whitespaces),
            icon: icon,
            price: price,
            cycle: cycle,
            genre: genre,
            renewal: Calendar.current.startOfDay(for: renewal),
            trial: trial,
            trialEnd: Calendar.current.startOfDay(for: trialEnd),
            memo: memo,
            created: created
        )
        store.upsert(sub)
        dismiss()
    }
}

// MARK: - 人気のサービス

struct SutionCatalogView: View {
    let onPick: (SutionService) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(SutionCatalog.byGenre, id: \.genre) { group in
                Section(group.genre) {
                    ForEach(group.services) { service in
                        Button {
                            onPick(service)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                SutionCatalogIcon(service: service)
                                Text(service.name)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(SutionMoney.yen(service.price) + service.cycle.label)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("人気のサービス")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 一覧用のアイコン。App Storeから取ってくる（取れなければSF Symbol）。
private struct SutionCatalogIcon: View {
    let service: SutionService
    @State private var url: URL?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Group {
            if let url {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color(.secondarySystemBackground)
                }
            } else {
                Color(.secondarySystemBackground)
                    .overlay {
                        Image(systemName: service.symbol)
                            .foregroundStyle(.primary)
                    }
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.08), radius: 2.4, y: 1.2)
        .task {
            guard let term = service.appTerm, url == nil else { return }
            url = await SutionAppStore.search(term, limit: 1).first?.artwork
        }
    }
}

// MARK: - App Storeでアイコンを探す

struct SutionAppSearchView: View {
    let initialTerm: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var term = ""
    @State private var results: [SutionAppStore.App] = []
    @State private var searching = false
    @State private var downloading: Int?

    var body: some View {
        List(results) { app in
            Button {
                pick(app)
            } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: app.artwork) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color(.secondarySystemBackground)
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(app.trackName)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    if downloading == app.id {
                        ProgressView()
                    }
                }
            }
            .disabled(downloading != nil)
        }
        .overlay {
            if searching {
                ProgressView()
            } else if results.isEmpty && !term.isEmpty {
                ContentUnavailableView.search(text: term)
            }
        }
        .navigationTitle("App Storeから探す")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $term, placement: .navigationBarDrawer(displayMode: .always), prompt: "アプリ名")
        .onSubmit(of: .search) { Task { await search() } }
        .task {
            guard term.isEmpty, !initialTerm.isEmpty else { return }
            term = initialTerm
            await search()
        }
    }

    private func search() async {
        let q = term.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        results = await SutionAppStore.search(q)
        searching = false
    }

    private func pick(_ app: SutionAppStore.App) {
        guard let url = app.artwork else { return }
        downloading = app.id
        Task {
            if let file = await SutionAppStore.download(url) {
                onPick(file)
                dismiss()
            }
            downloading = nil
        }
    }
}

// MARK: - アイコンと色を選ぶ

/// SF Symbolと背景の色を選ぶ。上に仕上がりを出し、右上の「完了」で決める。
struct SutionSymbolPicker: View {
    let initialSymbol: String?
    let initialColor: String?
    let onPick: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var symbol = "app.fill"
    @State private var color = SutionSymbolPicker.colors[0]
    @State private var custom = ""
    @State private var started = false

    static let colors = [
        "#FF4A4B", "#FF9500", "#FFCC00", "#34C759", "#00C7BE", "#30B0C7",
        "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#A2845E", "#1C1C1E",
    ]

    private let symbols = [
        "music.note", "play.rectangle.fill", "tv.fill", "film.fill", "headphones", "mic.fill",
        "sparkles", "brain.head.profile", "cpu", "icloud.fill", "externaldrive.fill", "server.rack",
        "gamecontroller.fill", "newspaper.fill", "book.fill", "books.vertical.fill", "magazine.fill",
        "briefcase.fill", "doc.text.fill", "paintbrush.fill", "camera.fill", "photo.fill",
        "cart.fill", "bag.fill", "creditcard.fill", "car.fill", "tram.fill", "airplane",
        "fork.knife", "cup.and.saucer.fill", "dumbbell.fill", "figure.run", "heart.fill",
        "cross.case.fill", "house.fill", "wifi", "phone.fill", "envelope.fill", "lock.shield.fill",
        "graduationcap.fill", "pawprint.fill", "leaf.fill", "star.fill", "app.fill",
    ]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SutionIconView(icon: .tinted(symbol, color), name: "", size: 92)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                // 色
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 12) {
                    ForEach(Self.colors, id: \.self) { hex in
                        Button { color = hex } label: {
                            Circle()
                                .fill(Color(sutionHex: hex))
                                .frame(width: 40, height: 40)
                                .overlay {
                                    if hex == color {
                                        Circle().strokeBorder(Color(.systemBackground), lineWidth: 3)
                                        Circle().strokeBorder(Color(sutionHex: hex), lineWidth: 1.5).padding(-4)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hex)
                    }
                }

                // 名前で入れる
                HStack {
                    TextField("SF Symbolの名前（例: music.note）", text: $custom)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                    Button("使う") {
                        let name = custom.trimmingCharacters(in: .whitespaces)
                        if UIImage(systemName: name) != nil { symbol = name }
                    }
                    .disabled(UIImage(systemName: custom.trimmingCharacters(in: .whitespaces)) == nil)
                }

                // よく使うもの
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(symbols, id: \.self) { item in
                        Button { symbol = item } label: {
                            Image(systemName: item)
                                .font(.system(size: 22, weight: .medium))
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(item == symbol ? Color(sutionHex: color).opacity(0.2) : Color(.secondarySystemBackground))
                                )
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("アイコンと色")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完了") {
                    onPick(symbol, color)
                    dismiss()
                }
                .fontWeight(.semibold)
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            if let initialSymbol { symbol = initialSymbol }
            if let initialColor { color = initialColor }
        }
    }
}
