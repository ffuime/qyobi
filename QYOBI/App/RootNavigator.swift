import SwiftUI
import UIKit
import Combine

/// 画面のいちばん外側のナビゲーション（UIKit標準の UINavigationController）。
/// 重なり順は下から「トップ（タブとタブバー）→ アプリ」。
/// アプリは標準のpush遷移でタブバーごと覆うように重なり、タブバーはトップと一緒にスライドする。
/// タブバーを隠す処理はしない。外側のナビゲーションバーは常に隠し、アプリは自分のNavigationStackでツールバーを出す。
struct RootNavigator: UIViewControllerRepresentable {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, router: router)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let root = UIHostingController(rootView: AnyView(
            RootView()
                .environmentObject(store)
                .environmentObject(router)
        ))
        let nav = UINavigationController(rootViewController: root)
        nav.setNavigationBarHidden(true, animated: false)
        nav.delegate = context.coordinator
        context.coordinator.attach(nav)
        return nav
    }

    func updateUIViewController(_ nav: UINavigationController, context: Context) {}

    /// `AppRouter.path` とナビゲーションの中身をそろえる。
    final class Coordinator: NSObject, UINavigationControllerDelegate {
        private let store: PortalStore
        private let router: AppRouter
        private weak var nav: UINavigationController?
        private var cancellable: AnyCancellable?

        init(store: PortalStore, router: AppRouter) {
            self.store = store
            self.router = router
        }

        func attach(_ nav: UINavigationController) {
            self.nav = nav
            cancellable = router.$path
                .receive(on: RunLoop.main)
                .sink { [weak self] ids in self?.apply(ids) }
        }

        /// 開いているアプリの並び
        private func currentIDs() -> [String] {
            (nav?.viewControllers ?? []).compactMap { ($0 as? MiniAppHostingController)?.appID }
        }

        /// router.path が変わったら（アプリを開く・リンクから開く・トップに戻る）、ナビゲーションに反映する
        private func apply(_ ids: [String]) {
            guard let nav, let root = nav.viewControllers.first else { return }
            let current = nav.viewControllers.dropFirst().compactMap { $0 as? MiniAppHostingController }
            guard current.map(\.appID) != ids else { return }
            var controllers: [UIViewController] = [root]
            for (index, id) in ids.enumerated() {
                if index < current.count, current[index].appID == id {
                    controllers.append(current[index])
                } else {
                    controllers.append(MiniAppHostingController(appID: id, store: store, router: router))
                }
            }
            nav.setViewControllers(controllers, animated: nav.view.window != nil)
        }

        /// 戻るスワイプなどでナビゲーションが変わったら、router.path を合わせる
        func navigationController(_ nav: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
            let ids = currentIDs()
            if router.path != ids { router.path = ids }
        }
    }
}

/// 開いたアプリの画面。アプリごとに自分のNavigationStackを持ち、ツールバーやアプリ内の遷移はその中で行う。
final class MiniAppHostingController: UIHostingController<AnyView> {
    let appID: String

    init(appID: String, store: PortalStore, router: AppRouter) {
        self.appID = appID
        super.init(rootView: AnyView(
            NavigationStack {
                MiniAppRegistry.destination(for: appID)
            }
            .tint(.primary)
            .environmentObject(store)
            .environmentObject(router)
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

/// 戻るボタンを隠すと左端スワイプの「戻る」も止まるので、前の画面があるときは効くようにする。
/// アプリの中で画面を進めているとき（Mempのメモなど）は、外側ではなくアプリの中で1つ戻る。
extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        guard viewControllers.count > 1 else { return false }
        return !Self.hasDeeperStack(in: topViewController, excluding: self)
    }

    /// 中に、画面を進めているナビゲーションがあるか
    private static func hasDeeperStack(in controller: UIViewController?, excluding outer: UINavigationController) -> Bool {
        guard let controller else { return false }
        if let nav = controller as? UINavigationController, nav !== outer, nav.viewControllers.count > 1 {
            return true
        }
        return controller.children.contains { hasDeeperStack(in: $0, excluding: outer) }
    }
}
