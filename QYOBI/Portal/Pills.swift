import SwiftUI

/// ツールバーに並べるピルたち。iOS 26はLiquid Glass、それ以前はマテリアルのカプセル。
/// ネイティブのToolbarItemGroupは中身が切り替わると項目が消える不具合があるため、
/// 1つのToolbarItemの中に自前で並べる。
struct PillBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) { content }
            }
        } else {
            HStack(spacing: 8) { content }
        }
    }
}

struct Pill<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let row = HStack(spacing: 0) { content }
            .padding(.horizontal, 4)
            .frame(height: 40)
        if #available(iOS 26, *) {
            row.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            row
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }
}

struct PillButton: View {
    let title: String
    let symbol: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.3)
        .accessibilityLabel(title)
    }
}

struct PillTextButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }
}

/// ホーム左上に置くQYOBIのロゴ。
struct Wordmark: View {
    var body: some View {
        Image("Wordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: 24)
            .foregroundStyle(.primary)
            .accessibilityLabel("QYOBI")
    }
}
