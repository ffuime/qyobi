import SwiftUI
import UIKit

enum FlickDirection: CaseIterable, Hashable {
    case left, up, right, down

    var unit: CGSize {
        switch self {
        case .left: CGSize(width: -1, height: 0)
        case .up: CGSize(width: 0, height: -1)
        case .right: CGSize(width: 1, height: 0)
        case .down: CGSize(width: 0, height: 1)
        }
    }

    static func dominant(_ t: CGSize) -> FlickDirection {
        if abs(t.width) > abs(t.height) {
            return t.width < 0 ? .left : .right
        }
        return t.height < 0 ? .up : .down
    }
}

/// フリックで別の記号も打てるLiquidボタン。
/// フリックすると、ボタンから液体の粒がちぎれるように記号の泡が飛び出す。
/// 指を離しすぎると入力を取り消す。
struct FlickKey: View {
    /// 基本の大きさ。ボタンは1辺がこの長さの正方形（0は2つ分の幅）。
    static let size: CGFloat = 84
    static let spacing: CGFloat = 16

    let label: String
    var flicks: [FlickDirection: String] = [:]
    /// 何列分の幅か（0キーは2）。文字は1列目の中央に置く。
    var columns = 1
    /// 左にフリックしたときの動作（左フリックに記号がないキーのみ。バックスペースに使う）
    var onSwipeLeft: (() -> Void)?
    let onInput: (String) -> Void

    @State private var bubbleOffset: CGSize = .zero
    @State private var direction: FlickDirection?
    @State private var isPressed = false
    @State private var isCancelled = false

    /// これ以上動かすとフリックになる距離
    private let threshold: CGFloat = 22
    /// 泡が飛び出す最大の距離
    private let maxTravel: CGFloat = 120
    /// ここより離れると入力を取り消す距離
    private let cancelDistance: CGFloat = 170
    private let bubbleSize: CGFloat = 58

    private var width: CGFloat {
        Self.size * CGFloat(columns) + Self.spacing * CGFloat(columns - 1)
    }

    var body: some View {
        keyVisual
            .frame(width: width, height: Self.size)
            .scaleEffect(isPressed && direction == nil && !isCancelled ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isPressed)
            .contentShape(Capsule())
            .gesture(dragGesture)
            .zIndex(direction == nil ? 0 : 1)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onInput(label) }
    }

    // MARK: 見た目

    @ViewBuilder
    private var keyVisual: some View {
        if #available(iOS 26, *) {
            // 同じコンテナの中のガラスは近いと溶け合い、離れるとちぎれる。
            GlassEffectContainer(spacing: 40) {
                ZStack {
                    keyFace
                        .glassEffect(.regular.interactive(), in: .capsule)
                    if !flicks.isEmpty {
                        bubbleFace
                            .frame(width: bubbleSize, height: bubbleSize)
                            .glassEffect(.regular, in: .circle)
                            .offset(bubbleOffset)
                    }
                }
            }
        } else {
            ZStack {
                keyFace
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                if !flicks.isEmpty && direction != nil {
                    bubbleFace
                        .frame(width: bubbleSize, height: bubbleSize)
                        .background(.thickMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                        .offset(bubbleOffset)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    private var keyFace: some View {
        Text(label)
            .font(.system(size: 32, weight: .medium, design: .rounded))
            .foregroundStyle(.primary)
            .opacity(direction == nil ? 1 : 0.35)
            .frame(width: Self.size, height: Self.size)
            .frame(width: width, alignment: .leading)
    }

    private var bubbleFace: some View {
        Text(direction.flatMap { flicks[$0] } ?? "")
            .font(.system(size: 28, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .opacity(direction == nil ? 0 : 1)
    }

    // MARK: 操作

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                isPressed = true
                let t = value.translation
                let distance = hypot(t.width, t.height)
                let dir = FlickDirection.dominant(t)

                // 離れすぎたら取り消し。泡は吸い込まれて戻る
                if distance > cancelDistance {
                    if !isCancelled {
                        isCancelled = true
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                            direction = nil
                            bubbleOffset = .zero
                        }
                    }
                    return
                }
                isCancelled = false

                if distance > threshold, flicks[dir] != nil {
                    if direction != dir {
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                    let along = dir.unit.width * t.width + dir.unit.height * t.height
                    let travel = min(max(along, 0), maxTravel)
                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.75)) {
                        direction = dir
                        bubbleOffset = CGSize(width: dir.unit.width * travel, height: dir.unit.height * travel)
                    }
                } else if direction != nil {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        direction = nil
                        bubbleOffset = .zero
                    }
                }
            }
            .onEnded { value in
                let distance = hypot(value.translation.width, value.translation.height)
                let t = value.translation
                let isLeftSwipe = t.width < -threshold * 1.5 && abs(t.width) > abs(t.height)
                if !isCancelled {
                    if let dir = direction, let symbol = flicks[dir] {
                        onInput(symbol)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } else if isLeftSwipe, flicks[.left] == nil, let onSwipeLeft {
                        onSwipeLeft()
                        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                    } else if distance < 44 {
                        onInput(label)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
                isPressed = false
                isCancelled = false
                // 泡がボタンに吸い込まれて戻る
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
                    direction = nil
                    bubbleOffset = .zero
                }
            }
    }
}
