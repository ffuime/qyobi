import SwiftUI
import UIKit

/// アプリを開く／戻るときにタブバーがパッと消えないようにする。
/// 本物のタブバーはSwiftUIの `.toolbar(.hidden, for: .tabBar)` で隠し、
/// 遷移のあいだだけタブバーの写しを最初の画面と一緒にスライドさせる（戻るスワイプにも追従）。
@MainActor
enum TabBarTransition {
    fileprivate static var snapshot: UIView?
    fileprivate static var snapshotFrame: CGRect = .zero

    /// 見えているタブバーを写しておく
    fileprivate static func capture(from controller: UIViewController) {
        guard let tabs = controller.tabBarController else { return }
        let bar = tabs.tabBar
        guard bar.window != nil, !bar.isHidden, bar.alpha > 0.99,
              bar.frame.intersects(tabs.view.bounds),
              let copy = bar.snapshotView(afterScreenUpdates: false) else { return }
        copy.isUserInteractionEnabled = false
        snapshot = copy
        snapshotFrame = bar.frame
    }

    /// 写しを `from` から `to` へ、遷移と一緒に動かす
    fileprivate static func slide(in controller: UIViewController, from: CGFloat, to: CGFloat, hideRealBar: Bool) {
        guard let tabs = controller.tabBarController,
              let coordinator = controller.transitionCoordinator,
              let copy = snapshot else { return }
        let width = tabs.view.bounds.width
        copy.removeFromSuperview()
        copy.frame = snapshotFrame
        copy.transform = CGAffineTransform(translationX: from * width, y: 0)
        tabs.view.addSubview(copy)
        let bar = tabs.tabBar
        if hideRealBar { bar.alpha = 0 }
        coordinator.animate(alongsideTransition: { _ in
            copy.transform = CGAffineTransform(translationX: to * width, y: 0)
        }, completion: { _ in
            copy.removeFromSuperview()
            copy.transform = .identity
            if hideRealBar { bar.alpha = 1 }
        })
    }
}

/// 一番上の画面に置き、タブバーが見えているあいだに写しを取っておく。
struct TabBarSnapshotSource: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                TabBarTransition.capture(from: self)
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            TabBarTransition.capture(from: self)
            super.viewWillDisappear(animated)
        }

        override func traitCollectionDidChange(_ previous: UITraitCollection?) {
            super.traitCollectionDidChange(previous)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                TabBarTransition.capture(from: self)
            }
        }
    }
}

/// アプリの画面に置く。開くときは写しが左へ出ていき、戻るときは左から戻ってくる。
struct TabBarSlide: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        /// ナビゲーションに積まれている画面（この部品を含むもの）
        private var screen: UIViewController? {
            var current: UIViewController? = self
            while let c = current {
                if c.parent is UINavigationController { return c }
                current = c.parent
            }
            return nil
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard animated, let screen, screen.isMovingToParent else { return }
            TabBarTransition.slide(in: screen, from: 0, to: -1, hideRealBar: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard animated, let screen, screen.isMovingFromParent else { return }
            TabBarTransition.slide(in: screen, from: -1, to: 0, hideRealBar: true)
        }
    }
}
