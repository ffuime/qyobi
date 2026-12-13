import SwiftUI
import UIKit

/// アプリを開く／戻るときにタブバーがパッと消えないようにする。
/// 本物のタブバーはSwiftUIの `.toolbar(.hidden, for: .tabBar)` で隠し、
/// 遷移のあいだだけタブバーの写しを最初の画面と一緒にスライドさせる（戻るスワイプにも追従）。
/// 画面の出入りではなく、ナビゲーションのpush／popそのものを捕まえて動かす。
@MainActor
enum TabBarTransition {
    private static var installed = false
    private static var snapshot: UIView?
    private static var snapshotFrame: CGRect = .zero

    static func install() {
        guard !installed else { return }
        installed = true
        let pairs: [(Selector, Selector)] = [
            (#selector(UINavigationController.pushViewController(_:animated:)),
             #selector(UINavigationController.qyobi_push(_:animated:))),
            (#selector(UINavigationController.popViewController(animated:)),
             #selector(UINavigationController.qyobi_pop(animated:))),
            (#selector(UINavigationController.popToViewController(_:animated:)),
             #selector(UINavigationController.qyobi_popTo(_:animated:))),
            (#selector(UINavigationController.popToRootViewController(animated:)),
             #selector(UINavigationController.qyobi_popToRoot(animated:))),
            (#selector(UINavigationController.setViewControllers(_:animated:)),
             #selector(UINavigationController.qyobi_set(_:animated:))),
        ]
        for (original, replacement) in pairs {
            guard let a = class_getInstanceMethod(UINavigationController.self, original),
                  let b = class_getInstanceMethod(UINavigationController.self, replacement) else { continue }
            method_exchangeImplementations(a, b)
        }
    }

    /// 遷移の前に呼ぶ。最初の画面から離れるなら、見えているタブバーを写しておく。
    static func before(_ nav: UINavigationController, newCount: Int) -> Int {
        let old = nav.viewControllers.count
        if old == 1, newCount > 1 { capture(nav) }
        return old
    }

    /// 遷移を始めたあとに呼ぶ。
    static func after(_ nav: UINavigationController, oldCount: Int, animated: Bool) {
        let new = nav.viewControllers.count
        guard animated, nav.tabBarController != nil else { return }
        if oldCount == 1, new > 1 {
            slide(nav, from: 0, to: -1, hideRealBar: false)
        } else if oldCount > 1, new == 1 {
            slide(nav, from: -1, to: 0, hideRealBar: true)
        }
    }

    private static func capture(_ nav: UINavigationController) {
        guard let tabs = nav.tabBarController else { return }
        let bar = tabs.tabBar
        guard bar.window != nil, !bar.isHidden, bar.alpha > 0.5,
              let copy = bar.snapshotView(afterScreenUpdates: false) else { return }
        copy.isUserInteractionEnabled = false
        snapshot = copy
        snapshotFrame = bar.frame
    }

    private static func slide(_ nav: UINavigationController, from: CGFloat, to: CGFloat, hideRealBar: Bool) {
        guard let tabs = nav.tabBarController, let copy = snapshot else { return }
        let width = tabs.view.bounds.width
        copy.layer.removeAllAnimations()
        copy.removeFromSuperview()
        copy.transform = .identity
        copy.frame = snapshotFrame
        copy.transform = CGAffineTransform(translationX: from * width, y: 0)
        tabs.view.addSubview(copy)
        let bar = tabs.tabBar
        if hideRealBar { bar.alpha = 0 }

        let finish = {
            copy.removeFromSuperview()
            copy.transform = .identity
            if hideRealBar { bar.alpha = 1 }
        }
        if let coordinator = nav.transitionCoordinator {
            coordinator.animate(alongsideTransition: { _ in
                copy.transform = CGAffineTransform(translationX: to * width, y: 0)
            }, completion: { _ in finish() })
        } else {
            UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseInOut], animations: {
                copy.transform = CGAffineTransform(translationX: to * width, y: 0)
            }, completion: { _ in finish() })
        }
    }
}

extension UINavigationController {
    // 入れ替え後は、下の qyobi_xxx を呼ぶと元の処理が動く。

    @objc fileprivate func qyobi_push(_ controller: UIViewController, animated: Bool) {
        let old = TabBarTransition.before(self, newCount: viewControllers.count + 1)
        qyobi_push(controller, animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated)
    }

    @objc fileprivate func qyobi_pop(animated: Bool) -> UIViewController? {
        let old = TabBarTransition.before(self, newCount: viewControllers.count - 1)
        let result = qyobi_pop(animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated)
        return result
    }

    @objc fileprivate func qyobi_popTo(_ controller: UIViewController, animated: Bool) -> [UIViewController]? {
        let old = TabBarTransition.before(self, newCount: (viewControllers.firstIndex(of: controller) ?? 0) + 1)
        let result = qyobi_popTo(controller, animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated)
        return result
    }

    @objc fileprivate func qyobi_popToRoot(animated: Bool) -> [UIViewController]? {
        let old = TabBarTransition.before(self, newCount: 1)
        let result = qyobi_popToRoot(animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated)
        return result
    }

    @objc fileprivate func qyobi_set(_ controllers: [UIViewController], animated: Bool) {
        let old = TabBarTransition.before(self, newCount: controllers.count)
        qyobi_set(controllers, animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated)
    }
}
