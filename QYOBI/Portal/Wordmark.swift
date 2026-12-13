import SwiftUI

/// ホームのタイトル位置に置くQYOBIのロゴ。
struct Wordmark: View {
    var height: CGFloat = 24

    var body: some View {
        Image("Wordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .foregroundStyle(.primary)
            .accessibilityLabel("QYOBI")
    }
}
