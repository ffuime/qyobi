import SwiftUI

/// 横画面のスライド再生。
/// 左右スワイプ・画面の左右をタップ・下のボタン・キーボード（矢印、スペース、PageUp/Down。プレゼンリモコン）で送り戻し。
/// まん中をタップするとボタンを出し入れする。
struct PrezoPlayer: View {
    let deck: PrezoDeck
    let url: URL
    var onClose: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    @State private var renderer: PrezoRenderer
    @State private var index: Int
    @State private var showControls = true
    @State private var showGrid = false
    @State private var hideTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    init(deck: PrezoDeck, url: URL, onClose: @escaping (Int) -> Void) {
        self.deck = deck
        self.url = url
        self.onClose = onClose
        _renderer = State(initialValue: PrezoRenderer(url: url))
        _index = State(initialValue: min(max(deck.lastPage, 0), max(deck.pageCount - 1, 0)))
    }

    private var count: Int { deck.pageCount }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black

                TabView(selection: $index) {
                    ForEach(0..<count, id: \.self) { i in
                        PrezoSlide(renderer: renderer, index: i, size: geo.size, scale: scale)
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                tap(at: location.x, width: geo.size.width)
            }
            .overlay {
                if showControls {
                    controls
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.rightArrow, .downArrow, .space, .pageDown, .return]) { _ in
            next()
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .upArrow, .pageUp, .delete]) { _ in
            previous()
            return .handled
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .qyobiHaptic(.selection, trigger: index)
        .onAppear {
            OrientationLock.set(.landscape)
            UIApplication.shared.isIdleTimerDisabled = true
            focused = true
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
            OrientationLock.set(.portrait)
            onClose(index)
        }
        .sheet(isPresented: $showGrid) {
            PrezoGrid(renderer: renderer, count: count, current: index) { page in
                index = page
                showGrid = false
            }
        }
    }

    // MARK: - ボタン

    private var controls: some View {
        VStack {
            HStack(spacing: 12) {
                PrezoRoundButton(systemImage: "xmark", label: "閉じる") { close() }
                Text(deck.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                Spacer()
                PrezoRoundButton(systemImage: "square.grid.2x2", label: "スライド一覧") {
                    showGrid = true
                }
            }
            Spacer()
            HStack(spacing: 20) {
                PrezoRoundButton(systemImage: "chevron.left", label: "前のスライド") { previous() }
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.4 : 1)
                Text("\(index + 1) / \(count)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                    .frame(minWidth: 72)
                PrezoRoundButton(systemImage: "chevron.right", label: "次のスライド") { next() }
                    .disabled(index >= count - 1)
                    .opacity(index >= count - 1 ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
    }

    // MARK: - 操作

    private func tap(at x: CGFloat, width: CGFloat) {
        if x < width * 0.3 {
            previous()
        } else if x > width * 0.7 {
            next()
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
            if showControls { scheduleHide() }
        }
    }

    private func next() {
        guard index < count - 1 else { return }
        withAnimation(.easeInOut(duration: 0.3)) { index += 1 }
        scheduleHide()
    }

    private func previous() {
        guard index > 0 else { return }
        withAnimation(.easeInOut(duration: 0.3)) { index -= 1 }
        scheduleHide()
    }

    private func close() {
        dismiss()
    }

    /// ボタンは3秒さわらないと消える。
    private func scheduleHide() {
        hideTask?.cancel()
        guard showControls else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
        }
    }
}

/// スライド1枚。画面いっぱいに収まる大きさで描く。
struct PrezoSlide: View {
    let renderer: PrezoRenderer
    let index: Int
    let size: CGSize
    let scale: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: size) {
            image = await renderer.image(index, fitting: size, scale: scale)
            // となりのスライドも先に描いておく
            _ = await renderer.image(index + 1, fitting: size, scale: scale)
        }
    }
}

/// 丸いボタン。iOS 26はLiquid Glass。
struct PrezoRoundButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)

        if #available(iOS 26, *) {
            button.glassEffect(.regular.interactive(), in: Circle())
        } else {
            button.background(.ultraThinMaterial, in: Circle())
        }
    }
}

/// スライド一覧。押したスライドへとぶ。
struct PrezoGrid: View {
    let renderer: PrezoRenderer
    let count: Int
    let current: Int
    var onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale

    private static let thumbSize = CGSize(width: 200, height: 112)

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 18) {
                        ForEach(0..<count, id: \.self) { i in
                            Button {
                                onSelect(i)
                            } label: {
                                VStack(spacing: 6) {
                                    PrezoThumbnail(renderer: renderer, index: i, size: Self.thumbSize, scale: scale)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(i == current ? Color.prezo : Color.primary.opacity(0.12),
                                                              lineWidth: i == current ? 3 : 0.5)
                                        )
                                    Text("\(i + 1)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(i == current ? Color.prezo : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                    }
                    .padding()
                }
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
            .navigationTitle("スライド")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("閉じる")
                }
            }
        }
    }
}

struct PrezoThumbnail: View {
    let renderer: PrezoRenderer
    let index: Int
    let size: CGSize
    let scale: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.secondarySystemFill))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task {
            image = await renderer.image(index, fitting: size, scale: scale)
        }
    }
}
