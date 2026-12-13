import SwiftUI
import UIKit

/// アプリを開く／戻るときにタブバーがパッと消えないようにする。
/// 本物のタブバーはSwiftUIの `.toolbar(.hidden, for: .tabBar)` で隠す（変えない）。
/// タブバーが見えているあいだに写しを取っておき、push／popのあいだだけ写しを画面と一緒にスライドさせる。
/// 戻るスワイプでは写しが指に追従し、やめたときは写しを消して本物に戻す。
@MainActor
enum TabBarTransition {
    private static var installed = false
    /// 取っておいた写し（タブバーが見えているときに更新）
    private static var snapshot: UIView?
    private static var snapshotFrame: CGRect = .zero
    /// 遷移中は写しを取り直さない
    private static var transitioning = false
    private static var captureScheduled = false
    /// 遷移のあいだだけ表示している写し
    private static weak var activeCopy: UIView?

    // MARK: 調査用ログ（原因がわかったら消す）

    static func log(_ message: @autoclosure () -> String) {
        NSLog("[TabBar] %@", message())
    }

    // MARK: 入れ替え

    static func install() {
        guard !installed else { return }
        installed = true
        typealias Nav = UINavigationController
        swap(Nav.self, #selector(Nav.pushViewController(_:animated:)), #selector(Nav.qyobi_push(_:animated:)))
        swap(Nav.self, #selector(Nav.popViewController(animated:)), #selector(Nav.qyobi_pop(animated:)))
        swap(Nav.self, #selector(Nav.popToViewController(_:animated:)), #selector(Nav.qyobi_popTo(_:animated:)))
        swap(Nav.self, #selector(Nav.popToRootViewController(animated:)), #selector(Nav.qyobi_popToRoot(animated:)))
        swap(Nav.self, #selector(Nav.setViewControllers(_:animated:)), #selector(Nav.qyobi_set(_:animated:)))
        swap(UITabBar.self, #selector(UITabBar.layoutSubviews), #selector(UITabBar.qyobi_layoutSubviews))
        log("installed")
    }

    private static func swap(_ cls: AnyClass, _ original: Selector, _ replacement: Selector) {
        guard let a = class_getInstanceMethod(cls, original),
              let b = class_getInstanceMethod(cls, replacement) else {
            log("swizzle failed: \(original)")
            return
        }
        method_exchangeImplementations(a, b)
    }

    // MARK: 写しを取っておく

    /// タブバーのレイアウト後や、最初の画面に戻りきったときに呼ぶ。少し待ってから写す。
    static func scheduleCapture(_ bar: UITabBar) {
        guard !transitioning, !captureScheduled else { return }
        captureScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak bar] in
            captureScheduled = false
            guard let bar else { return }
            capture(bar)
        }
    }

    private static func capture(_ bar: UITabBar) {
        guard !transitioning else { return }
        guard bar.window != nil else { return log("capture skip: window nil") }
        guard !bar.isHidden else { return log("capture skip: isHidden") }
        guard bar.alpha > 0.5 else { return log("capture skip: alpha \(bar.alpha)") }
        guard bar.bounds.width > 0, bar.bounds.height > 0 else { return log("capture skip: empty bounds") }

        var copy: UIView? = bar.snapshotView(afterScreenUpdates: false)
        var method = "snapshotView"
        if copy == nil {
            // snapshotView が使えないときは、絵にして UIImageView にする
            let renderer = UIGraphicsImageRenderer(bounds: bar.bounds)
            let image = renderer.image { _ in
                _ = bar.drawHierarchy(in: bar.bounds, afterScreenUpdates: false)
            }
            copy = UIImageView(image: image)
            method = "drawHierarchy"
        }
        guard let copy, let superview = bar.superview else {
            return log("capture failed: copy or superview nil")
        }
        copy.isUserInteractionEnabled = false
        snapshot?.removeFromSuperview()
        snapshot = copy
        snapshotFrame = superview.convert(bar.frame, to: bar.window)
        log("captured via \(method), frame \(snapshotFrame)")
    }

    // MARK: push／pop

    /// 遷移の前に呼ぶ。今の画面数を返す。
    static func before(_ nav: UINavigationController) -> Int {
        nav.viewControllers.count
    }

    /// 遷移を始めたあとに呼ぶ。
    static func after(_ nav: UINavigationController, oldCount: Int, animated: Bool, kind: String) {
        let newCount = nav.viewControllers.count
        let crossesRoot = (oldCount == 1 && newCount > 1) || (oldCount > 1 && newCount == 1)
        guard crossesRoot else { return }
        log("\(kind) \(oldCount)→\(newCount) animated=\(animated)")
        guard animated else { return log("after skip: not animated") }
        guard let tabs = nav.tabBarController else { return log("after skip: tabBarController nil") }
        // 選んでいるタブの中の遷移だけ（シートの中などは対象外）
        guard let selected = tabs.selectedViewController, nav.view.isDescendant(of: selected.view) else {
            return log("after skip: not in selected tab")
        }
        if oldCount == 1 {
            slide(tabs, from: 0, to: -1, showing: false)
        } else {
            slide(tabs, from: -1, to: 0, showing: true)
        }
    }

    /// 写しを `from` から `to` へ、遷移と一緒に動かす（幅に対する割合）。
    /// showing = 最初の画面に戻る遷移。そのあいだ本物のタブバーは見えなくしておく。
    private static func slide(_ tabs: UITabBarController, from: CGFloat, to: CGFloat, showing: Bool) {
        guard let window = tabs.view.window else { return log("slide skip: window nil") }
        guard let copy = snapshot else { return log("slide skip: snapshot nil") }
        let coordinator = tabs.selectedViewController?.transitionCoordinator
            ?? (tabs.selectedViewController as? UINavigationController)?.transitionCoordinator
            ?? findCoordinator(in: tabs.selectedViewController)
        guard let coordinator else { return log("slide skip: transitionCoordinator nil") }

        activeCopy?.removeFromSuperview()
        let width = window.bounds.width
        copy.transform = .identity
        copy.frame = snapshotFrame
        copy.transform = CGAffineTransform(translationX: from * width, y: 0)
        window.addSubview(copy)
        activeCopy = copy
        transitioning = true

        let bar = tabs.tabBar
        if showing { bar.alpha = 0 }
        log("slide start from \(from) to \(to) interactive=\(coordinator.isInteractive)")

        coordinator.animate(alongsideTransition: { _ in
            copy.transform = CGAffineTransform(translationX: to * width, y: 0)
        }, completion: { context in
            copy.removeFromSuperview()
            copy.transform = .identity
            bar.alpha = 1
            transitioning = false
            log("slide end cancelled=\(context.isCancelled)")
            if showing && !context.isCancelled { scheduleCapture(bar) }
        })
    }

    /// 遷移中の画面から transitionCoordinator を探す
    private static func findCoordinator(in controller: UIViewController?) -> UIViewControllerTransitionCoordinator? {
        guard let controller else { return nil }
        if let c = controller.transitionCoordinator { return c }
        for child in controller.children {
            if let c = findCoordinator(in: child) { return c }
        }
        return nil
    }
}

extension UINavigationController {
    // 入れ替え後は、qyobi_xxx を呼ぶと元の処理が動く。

    @objc fileprivate func qyobi_push(_ controller: UIViewController, animated: Bool) {
        let old = TabBarTransition.before(self)
        qyobi_push(controller, animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated, kind: "push")
    }

    @objc fileprivate func qyobi_pop(animated: Bool) -> UIViewController? {
        let old = TabBarTransition.before(self)
        let result = qyobi_pop(animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated, kind: "pop")
        return result
    }

    @objc fileprivate func qyobi_popTo(_ controller: UIViewController, animated: Bool) -> [UIViewController]? {
        let old = TabBarTransition.before(self)
        let result = qyobi_popTo(controller, animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated, kind: "popTo")
        return result
    }

    @objc fileprivate func qyobi_popToRoot(animated: Bool) -> [UIViewController]? {
        let old = TabBarTransition.before(self)
        let result = qyobi_popToRoot(animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated, kind: "popToRoot")
        return result
    }

    @objc fileprivate func qyobi_set(_ controllers: [UIViewController], animated: Bool) {
        let old = TabBarTransition.before(self)
        qyobi_set(controllers, animated: animated)
        TabBarTransition.after(self, oldCount: old, animated: animated, kind: "set")
    }
}

extension UITabBar {
    @objc fileprivate func qyobi_layoutSubviews() {
        qyobi_layoutSubviews()
        TabBarTransition.scheduleCapture(self)
    }
}
