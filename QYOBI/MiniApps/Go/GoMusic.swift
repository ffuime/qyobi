import MediaPlayer
import SwiftUI

/// ミュージックアプリで再生中の曲。Goを開いている間、通知で新しくする。
@MainActor
@Observable
final class GoMusic {
    private let player = MPMusicPlayerController.systemMusicPlayer
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?

    private(set) var authorized = false
    private(set) var hasItem = false
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var artwork: UIImage?
    private(set) var isPlaying = false
    private(set) var song: GoSong?
    private(set) var lyrics: LyricsState = .none
    /// 曲名とアーティスト名のかわりに、時刻付きの歌詞を出しているか
    private(set) var showsLyrics = false
    /// 変わるたびに軽い触覚を鳴らす（曲送り、シャッフル、歌詞への切り替え）
    private(set) var haptic = 0

    enum LyricsState: Equatable {
        case none
        case loading
        case unavailable
        case failed
        case loaded(GoLyrics)

        var value: GoLyrics? {
            if case .loaded(let lyrics) = self { return lyrics }
            return nil
        }
    }

    /// 曲のどこを再生しているか（秒）
    var playbackTime: Double {
        let time = player.currentPlaybackTime
        return time.isFinite ? time : 0
    }

    /// 許可があって、曲があるときだけ行を出す
    var visible: Bool { authorized && hasItem }

    /// はじめて開いたときに、曲を読む許可を求める
    func requestAccess() async {
        guard MPMediaLibrary.authorizationStatus() == .notDetermined else { return }
        await Self.askForAccess()
        refresh()
    }

    private nonisolated static func askForAccess() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            MPMediaLibrary.requestAuthorization { _ in continuation.resume() }
        }
    }

    func start() {
        guard observers.isEmpty else {
            refresh()
            return
        }
        player.beginGeneratingPlaybackNotifications()
        let names: [Notification.Name] = [
            .MPMusicPlayerControllerNowPlayingItemDidChange,
            .MPMusicPlayerControllerPlaybackStateDidChange,
            UIApplication.didBecomeActiveNotification,
        ]
        for name in names {
            let object: Any? = name == UIApplication.didBecomeActiveNotification ? nil : player
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    func stop() {
        guard !observers.isEmpty else { return }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        player.endGeneratingPlaybackNotifications()
    }

    func refresh() {
        authorized = MPMediaLibrary.authorizationStatus() == .authorized
        guard authorized, let item = player.nowPlayingItem else {
            hasItem = false
            setSong(nil)
            return
        }
        hasItem = true
        isPlaying = player.playbackState == .playing
        let newTitle = item.title ?? ""
        let newArtist = item.artist ?? ""
        if let song, song.id == item.persistentID, song.title == newTitle, song.artist == newArtist { return }
        title = newTitle
        artist = newArtist
        artwork = item.artwork?.image(at: CGSize(width: 288, height: 288))
        setSong(GoSong(
            id: item.persistentID,
            title: newTitle,
            artist: newArtist,
            album: item.albumTitle ?? "",
            duration: item.playbackDuration,
            libraryLyrics: item.lyrics ?? ""
        ))
    }

    /// 曲が変わったら前の歌詞はすぐ消し、新しい曲の歌詞を探す
    private func setSong(_ next: GoSong?) {
        guard next != song else { return }
        song = next
        lyricsTask?.cancel()
        artworkTask?.cancel()
        lyrics = .none
        guard let next else {
            showsLyrics = false
            return
        }
        loadLyrics()
        guard artwork == nil else { return }
        artworkTask = Task { [weak self] in
            let image = await GoArtwork.image(for: next)
            guard !Task.isCancelled, let self, self.song == next, let image else { return }
            self.artwork = image
        }
    }

    func loadLyrics() {
        guard let song, !song.title.isEmpty else {
            lyrics = .unavailable
            return
        }
        lyricsTask?.cancel()
        lyrics = .loading
        lyricsTask = Task { [weak self] in
            let result: LyricsState
            do {
                result = try await song.findLyrics().map(LyricsState.loaded) ?? .unavailable
            } catch {
                result = .failed
            }
            guard !Task.isCancelled, let self, self.song == song else { return }
            self.lyrics = result
        }
    }

    // MARK: 操作

    func toggleLyrics() {
        showsLyrics.toggle()
        haptic += 1
    }

    /// 再生しているかどうかを返す
    @discardableResult
    func togglePlay() -> Bool {
        if player.playbackState == .playing {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        return isPlaying
    }

    /// いまの再生リストを混ぜなおして、ちがう曲から再生する
    func shuffleQueue() {
        player.shuffleMode = .off
        player.shuffleMode = .songs
        player.skipToNextItem()
        player.play()
        isPlaying = true
        haptic += 1
    }

    func next() {
        player.skipToNextItem()
        haptic += 1
    }

    func previous() {
        player.skipToPreviousItem()
        haptic += 1
    }
}

// MARK: - 曲の行

/// 画面の下の行。ジャケット（タップで再生・一時停止）、曲名とアーティスト名（または歌詞）、歌詞のボタン。
/// 左右のスワイプで曲送り、長押しでシャッフル再生。
struct GoMusicBar: View {
    let music: GoMusic
    let width: CGFloat

    /// ジャケットをタップしたあと少しだけ出す、再生・一時停止の記号
    @State private var flash: String?
    @State private var flashTask: Task<Void, Never>?
    @State private var showSheet = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let artworkSize: CGFloat = 56
    private static let textHeight: CGFloat = 48

    private var syncedShown: Bool { music.showsLyrics && (music.lyrics.value?.hasSynced ?? false) }

    var body: some View {
        HStack(spacing: 14) {
            artwork
            ZStack(alignment: .leading) {
                if syncedShown, let lyrics = music.lyrics.value {
                    GoLyricLines(music: music, lyrics: lyrics)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .contentShape(Rectangle())
                        .onTapGesture { showSheet = true }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(text: music.title, font: .system(size: 16, weight: .semibold), color: .primary)
                        MarqueeText(text: music.artist, font: .system(size: 14, weight: .regular), color: .secondary)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: Self.textHeight, maxHeight: Self.textHeight, alignment: .leading)
            .clipped()
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: syncedShown)
            lyricsButton
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 12).onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > 40, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                if dx < 0 { music.next() } else { music.previous() }
            }
        )
        .onLongPressGesture(minimumDuration: 0.5) { music.shuffleQueue() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "シャッフル再生") { music.shuffleQueue() }
        .sheet(isPresented: $showSheet) {
            GoLyricsSheet(music: music)
        }
    }

    /// 時刻付きの歌詞があれば行を切り替え、全文しかなければシートを開く。読めなかったときは読み直す。
    private var lyricsButton: some View {
        Button {
            switch music.lyrics {
            case .failed:
                music.loadLyrics()
            case .loaded(let lyrics):
                if lyrics.hasSynced { music.toggleLyrics() } else { showSheet = true }
            default:
                break
            }
        } label: {
            ZStack {
                switch music.lyrics {
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                case .failed:
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                default:
                    Image(systemName: syncedShown ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(music.lyrics.value == nil ? Color(.systemGray3) : Color.primary)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(music.lyrics.value == nil && music.lyrics != .failed)
        .accessibilityLabel(music.lyrics == .failed ? "歌詞をもう一度読み込む" : "歌詞")
        .accessibilityValue(music.lyrics == .loading ? "読み込み中" : (music.lyrics.value == nil ? "歌詞なし" : ""))
    }

    private var artwork: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return GoArtworkImage(image: music.artwork)
            .frame(width: Self.artworkSize, height: Self.artworkSize)
            .clipShape(shape)
            .overlay {
                if let flash {
                    ZStack {
                        shape.fill(Color.black.opacity(0.35))
                        Image(systemName: flash)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .transition(.opacity)
                }
            }
            .contentShape(shape)
            .onTapGesture {
                showFlash(music.togglePlay() ? "play.fill" : "pause.fill")
            }
            .accessibilityElement()
            .accessibilityLabel(music.isPlaying ? "一時停止" : "再生")
            .accessibilityAddTraits(.isButton)
    }

    private func showFlash(_ symbol: String) {
        flashTask?.cancel()
        withAnimation(.easeOut(duration: 0.12)) { flash = symbol }
        flashTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { flash = nil }
        }
    }
}

/// ジャケット。ないときは音符。
private struct GoArtworkImage: View {
    let image: UIImage?

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color(.secondarySystemFill)
                Image(systemName: "music.note")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 時刻付きの歌詞。上（曲名のところ）にいまの行、下（アーティスト名のところ）に次の行。
/// 次の行は、順番が来ると上へ動きながら大きく濃くなる。
private struct GoLyricLines: View {
    let music: GoMusic
    let lyrics: GoLyrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            // 歌いはじめの前は -1（「♪」）
            let current = lyrics.lineIndex(at: music.playbackTime + 0.15) ?? -1
            ZStack(alignment: .leading) {
                ForEach([current, current + 1].filter { $0 < lyrics.synced.count }, id: \.self) { index in
                    line(index, isCurrent: index == current)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.4), value: current)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("歌詞")
    }

    private func line(_ index: Int, isCurrent: Bool) -> some View {
        let text = index >= 0 ? lyrics.synced[index].text : ""
        return Text(text.isEmpty ? "♪" : text)
            .font(.system(size: 16, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scaleEffect(isCurrent ? 1 : 0.86, anchor: .leading)
            .opacity(isCurrent ? 1 : 0.45)
            .offset(y: isCurrent ? -12 : 12)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .offset(y: 18).combined(with: .opacity),
                removal: .offset(y: -18).combined(with: .opacity)
            ))
    }
}

// MARK: - 歌詞のシート

/// 歌詞の全文。高さいっぱいで、太字の大きい文字。背景はジャケットをぼかしたもの。
struct GoLyricsSheet: View {
    let music: GoMusic
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    HStack(spacing: 14) {
                        GoArtworkImage(image: music.artwork)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(music.title)
                                .font(.headline)
                            Text(music.artist)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let lyrics = music.lyrics.value {
                        text(lyrics)
                    } else if music.lyrics == .loading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        // 開いている間に、歌詞のない曲へ変わったとき
                        Text("この曲の歌詞はありません")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 48)
            }
            .background { GoArtworkBackdrop(image: music.artwork).ignoresSafeArea() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(.primary)
        // 背景が暗いので、いつも白い文字にする
        .environment(\.colorScheme, .dark)
        .presentationBackground(.black)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func text(_ lyrics: GoLyrics) -> some View {
        let lines = lyrics.fullLines
        // 文節で改行するiOSの仕組みを使うために、日本語の歌詞だと伝える（かなが入っていれば日本語）
        let isJapanese = lines.contains { $0.range(of: #"[\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil }
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.isEmpty {
                    Color.clear.frame(height: 12)
                } else {
                    Text(line)
                        .font(.title.bold())
                        .typesettingLanguage(Locale.Language(identifier: "ja"), isEnabled: isJapanese)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// ジャケットを画面いっぱいに広げてぼかし、文字が読めるように暗くする。
private struct GoArtworkBackdrop: View {
    let image: UIImage?

    var body: some View {
        Color(white: 0.12)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(1.3)
                        .blur(radius: 60, opaque: true)
                        .saturation(1.3)
                }
            }
            .overlay(Color.black.opacity(0.4))
            .clipped()
            .animation(.easeInOut(duration: 0.5), value: image)
    }
}

// MARK: - 流れる文字

/// 1行の文字。入りきらないときだけ、少し止まってからゆっくり横へ流れ、両端が薄くなる。
struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var started = Date.now

    private static let gap: CGFloat = 32
    private static let speed: CGFloat = 30
    private static let pause: Double = 2
    private static let fade: CGFloat = 14

    var body: some View {
        let overflows = textWidth > boxWidth + 0.5 && boxWidth > 0
        // 高さは文字、幅はもらった幅にする（長い曲名でも広がらない）
        Text(text)
            .font(font)
            .lineLimit(1)
            .hidden()
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                if overflows {
                    TimelineView(.animation) { context in
                        let x = offset(at: context.date)
                        HStack(spacing: Self.gap) {
                            label
                            label
                        }
                        .offset(x: -x)
                        .frame(width: boxWidth, alignment: .leading)
                        // 左端は、流れはじめてから薄くする
                        .mask { edgeFade(leading: min(Self.fade, x)) }
                    }
                } else {
                    label
                }
            }
            .clipped()
            .background {
                label
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            }
            .onChange(of: text) { _, _ in started = .now }
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    private func edgeFade(leading: CGFloat) -> some View {
        let width = max(boxWidth, 1)
        return LinearGradient(
            stops: [
                .init(color: leading > 0.5 ? .clear : .black, location: 0),
                .init(color: .black, location: max(leading, 0.5) / width),
                .init(color: .black, location: 1 - Self.fade / width),
                .init(color: .clear, location: 1),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var label: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    private func offset(at date: Date) -> CGFloat {
        let lap = textWidth + Self.gap
        let scroll = Double(lap / Self.speed)
        let elapsed = date.timeIntervalSince(started).truncatingRemainder(dividingBy: Self.pause + scroll)
        guard elapsed > Self.pause else { return 0 }
        return CGFloat(elapsed - Self.pause) * Self.speed
    }
}
