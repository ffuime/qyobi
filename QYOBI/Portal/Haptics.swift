import SwiftUI
import UIKit

/// 触覚フィードバックの入口。設定の「触覚フィードバック」を切ると、アプリ全体で鳴らさない。
enum Haptics {
    static let storageKey = "app.haptics"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func selection() {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

extension View {
    /// `sensoryFeedback` と同じ。設定で触覚フィードバックを切っているときは鳴らさない。
    func qyobiHaptic<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        sensoryFeedback(feedback, trigger: trigger) { _, _ in Haptics.enabled }
    }
}
