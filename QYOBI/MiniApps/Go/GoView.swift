import SwiftUI

/// Go：選んだプリセットの次の時刻まで、あと何分何秒か。色は白黒。
/// 長押しでプリセット、上下のスワイプで明るさ。ミュージックで曲を再生していると下に曲の行が出て、
/// 左右のスワイプで次の曲・前の曲へ。
struct GoView: View {
    private let go = GoStore.shared
    @State private var showPresets = false
    /// スワイプを始めたときの明るさと、いまの明るさ（スワイプ中だけ表示）
    @State private var brightnessStart: CGFloat?
    @State private var brightness: CGFloat = 0
    @State private var music = GoMusic()
    @State private var width: CGFloat = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            countdown(now: context.date)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .top) {
            if brightnessStart != nil {
                Label("\(Int((brightness * 100).rounded()))%", systemImage: "sun.max.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .modifier(GoCapsuleBackground())
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.snappy, value: brightnessStart == nil)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    guard let screen = Self.screen else { return }
                    if brightnessStart == nil {
                        // 明るさは縦のスワイプだけ
                        guard abs(value.translation.height) > abs(value.translation.width) else { return }
                        brightnessStart = screen.brightness
                    }
                    let level = min(1, max(0, (brightnessStart ?? 0) - value.translation.height / 400))
                    screen.brightness = level
                    brightness = level
                }
                .onEnded { value in
                    let wasBrightness = brightnessStart != nil
                    brightnessStart = nil
                    // 横のスワイプは曲送り。左で次の曲。
                    let dx = value.translation.width
                    guard !wasBrightness, music.visible, abs(dx) > 60, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                    if dx < 0 { music.next() } else { music.previous() }
                }
        )
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in showPresets = true }
        )
        // 画面の操作より後に重ねるので、曲の行をさわったときは行だけが反応する。カウントダウンの位置は動かない。
        .overlay(alignment: .bottom) {
            if music.visible {
                GoMusicBar(music: music, width: width * 0.82)
                    .padding(.bottom, 40)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: music.visible)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPresets) {
            GoPresetSheet()
        }
        .onChange(of: showPresets) { _, shown in
            if shown { Haptics.impact(.light) }
        }
        .qyobiHaptic(.impact(weight: .light), trigger: music.haptic)
        // 開いている間は自動でロックしない
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            music.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            music.stop()
        }
        .task {
            await music.requestAccess()
        }
        .task {
            // 開いたままでも、一時的なプリセットは1日で消える
            while !Task.isCancelled {
                go.expireTemporary()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    @ViewBuilder
    private func countdown(now: Date) -> some View {
        if let preset = go.selectedPreset, let next = GoData.nextTarget(for: preset, now: now) {
            let seconds = max(0, Int(next.date.timeIntervalSince(now).rounded(.up)))
            VStack(spacing: 12) {
                Text(next.time)
                    .font(.system(size: 27, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                if seconds >= 3600 {
                    // 1時間以上先は、数字のかわりにタイマーのアイコン
                    Image(systemName: "timer")
                        .font(.system(size: 96, weight: .ultraLight))
                        .foregroundStyle(.primary)
                        .accessibilityLabel("1時間以上あります")
                } else {
                    VStack(spacing: -17) {
                        remaining(seconds / 60, unit: "分")
                        remaining(seconds % 60, unit: "秒")
                    }
                }
            }
            .animation(.snappy, value: seconds)
            .animation(.snappy, value: next.time)
        } else {
            VStack(spacing: 14) {
                Text("プリセットがありません")
                    .font(.system(size: 17, weight: .light))
                Text("画面を長押しして追加できます")
                    .font(.footnote)
            }
            .foregroundStyle(.secondary)
        }
    }

    private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    private func remaining(_ value: Int, unit: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            // 数字ごとに同じ幅の枠に入れ、1つずつ回るようにする
            HStack(spacing: 0) {
                ForEach(Array(String(format: "%02d", value).enumerated()), id: \.offset) { _, character in
                    Text(String(character))
                        .font(.system(size: 112, weight: .ultraLight))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .frame(width: 76)
                }
            }
            Text(unit)
                .font(.system(size: 64, weight: .ultraLight))
                .opacity(0.6)
        }
        .foregroundStyle(.primary)
    }
}

private struct GoCapsuleBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}
