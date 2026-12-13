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

    var hintAlignment: Alignment {
        switch self {
        case .left: .leading
        case .up: .top
        case .right: .trailing
        case .down: .bottom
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
struct FlickKey: View {
    let label: String
    var flicks: [FlickDirection: String] = [:]
    let onInput: (String) -> Void

    @State private var bubbleOffset: CGSize = .zero
    @State private var direction: FlickDirection?
    @State private var isPressed = false

    private let threshold: CGFloat = 22
    private let maxTravel: CGFloat = 70
    private let bubbleSize: CGFloat = 54
    private let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)

    var body: some View {
        keyVisual
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .scaleEffect(isPressed && direction == nil ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isPressed)
            .contentShape(shape)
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
            GlassEffectContainer(spacing: 36) {
                ZStack {
                    keyFace
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .glassEffect(.regular.interactive(), in: shape)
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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial, in: shape)
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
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
        ZStack {
            Text(label)
                .font(.system(size: 30, weight: .medium, design: .rounded))
                .opacity(direction == nil ? 1 : 0.35)
            ForEach(Array(flicks.keys), id: \.self) { dir in
                Text(flicks[dir] ?? "")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(direction == dir ? .primary : .secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dir.hintAlignment)
            }
        }
        .foregroundStyle(.primary)
    }

    private var bubbleFace: some View {
        Text(direction.flatMap { flicks[$0] } ?? "")
            .font(.system(size: 26, weight: .semibold, design: .rounded))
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

                if distance > threshold, flicks[dir] != nil {
                    if direction != dir {
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                    let along = dir.unit.width * t.width + dir.unit.height * t.height
                    let travel = min(max(along, 0), maxTravel)
                    withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.75)) {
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
                if let dir = direction, let symbol = flicks[dir] {
                    onInput(symbol)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } else if distance < threshold * 2 {
                    onInput(label)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                isPressed = false
                // 泡がボタンに吸い込まれて戻る
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
                    direction = nil
                    bubbleOffset = .zero
                }
            }
    }
}
