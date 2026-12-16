import UIKit

/// 画面の向き。アプリは縦固定で、スライドの再生中（Prezo）だけ横にする。
/// Info.plist では縦・横どちらも許可しておき、ここで返す向きで絞る。
final class QYOBIAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    /// 向きを `mask` に変えて、すぐに回転させる。
    @MainActor
    static func set(_ mask: UIInterfaceOrientationMask) {
        self.mask = mask
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}
