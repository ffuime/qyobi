import SwiftUI
import UIKit
import Combine

/// 画面のいちばん外側のナビゲーション（UIKit標準の UINavigationController）。
/// 重なり順は下から「トップ（タブとタブバー）→ アプリ」。アプリは標準のpush遷移でタブバーごと覆う。
/// ナビゲーションバーは1本だけで、トップもアプリもここにタイトルとツールバーを出す（遷移ではボタンだけが入れ替わる）。
/// アプリの中で画面を進めるときも、このナビゲーションに積む（`qyobiDestination`）。
struct RootNavigator: UIViewControllerRepresentable {
    @EnvironmentObject private var store: PortalStore
    @EnvironmentObject private var router: AppRouter

    func makeCoordinator() -> Coordinator {
        Coordinator(navigator: QYOBINavigator(store: store, router: router), router: router)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let navigator = context.coordinator.navigator
        let root = ScreenHostingController(rootView: navigator.wrap(RootView()))
        let nav = UINavigationController(rootViewController: root)
        nav.delegate = context.coordinator
        navigator.nav = nav
        context.coordinator.attach()
        return nav
    }

    func updateUIViewController(_ nav: UINavigationController, context: Context) {}

    /// `AppRouter.path`（開いているアプリ）とナビゲーションの中身をそろえる。
    final class Coordinator: NSObject, UINavigationControllerDelegate {
        let navigator: QYOBINavigator
        private let router: AppRouter
        private var cancellables: [AnyCancellable] = []

        init(navigator: QYOBINavigator, router: AppRouter) {
            self.navigator = navigator
            self.router = router
        }

        func attach() {
            cancellables = [
                router.$path
                    .receive(on: RunLoop.main)
                    .sink { [weak self] ids in self?.apply(ids) },
                router.$tab
                    .receive(on: RunLoop.main)
                    .sink { [weak self] _ in self?.updateBar(animated: false) },
            ]
        }

        /// ナビゲーションバーを出さないアプリ（画面の一番上から自分の中身を出す）
        private static let barlessApps: Set<String> = ["kono"]

        /// 検索タブのトップでは、共通のバーを隠す（検索タブは自分のバーで検索欄を出す）。
        /// バーを出さないアプリの最初の画面でも隠す。
        private func shouldHideBar(for controller: UIViewController?) -> Bool {
            guard let nav = navigator.nav, let controller else { return false }
            if let app = controller as? MiniAppHostingController, Self.barlessApps.contains(app.appID) {
                return true
            }
            return controller === nav.viewControllers.first && router.tab == .search
        }

        private func updateBar(animated: Bool) {
            guard let nav = navigator.nav else { return }
            let hide = shouldHideBar(for: nav.topViewController)
            if nav.isNavigationBarHidden != hide {
                nav.setNavigationBarHidden(hide, animated: animated)
            }
        }

        func navigationController(_ nav: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
            let hide = shouldHideBar(for: viewController)
            if nav.isNavigationBarHidden != hide {
                nav.setNavigationBarHidden(hide, animated: animated)
            }
        }

        private func miniApps(_ nav: UINavigationController) -> [MiniAppHostingController] {
            nav.viewControllers.compactMap { $0 as? MiniAppHostingController }
        }

        /// アプリを開く・リンクから開く・トップに戻る
        private func apply(_ ids: [String]) {
            guard let nav = navigator.nav, let root = nav.viewControllers.first else { return }
            let current = miniApps(nav)
            let currentIDs = current.map(\.appID)
            guard currentIDs != ids else { return }
            let animated = nav.view.window != nil

            if ids.count == currentIDs.count + 1, ids.starts(with: currentIDs) {
                // 1つ開く（いつものpush）
                nav.pushViewController(navigator.miniApp(ids[ids.count - 1]), animated: animated)
            } else if ids.count < currentIDs.count, currentIDs.starts(with: ids) {
                // 戻る
                if let last = ids.indices.last {
                    nav.popToViewController(current[last], animated: animated)
                } else {
                    nav.popToRootViewController(animated: animated)
                }
            } else {
                var controllers: [UIViewController] = [root]
                for (index, id) in ids.enumerated() {
                    if index < current.count, current[index].appID == id {
                        controllers.append(current[index])
                    } else {
                        controllers.append(navigator.miniApp(id))
                    }
                }
                nav.setViewControllers(controllers, animated: animated)
            }
        }

        /// 戻るスワイプなどでナビゲーションが変わったら、router.path を合わせる
        func navigationController(_ nav: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
            let ids = miniApps(nav).map(\.appID)
            if router.path != ids { router.path = ids }
        }
    }
}

/// 画面を積む係。SwiftUIの画面に環境（ストア・ルーター・色）をそろえて渡す。
final class QYOBINavigator {
    weak var nav: UINavigationController?
    let store: PortalStore
    let router: AppRouter

    init(store: PortalStore, router: AppRouter) {
        self.store = store
        self.router = router
    }

    func wrap<V: View>(_ view: V) -> AnyView {
        AnyView(
            view
                .navigationBarBackButtonHidden(true)
                .tint(.primary)
                .environmentObject(store)
                .environmentObject(router)
                .environment(\.qyobiNavigator, self)
        )
    }

    func miniApp(_ id: String) -> MiniAppHostingController {
        MiniAppHostingController(appID: id, rootView: wrap(MiniAppRegistry.destination(for: id)))
    }

    /// いちばん上の画面を閉じる（1つ戻る）
    func pop() {
        nav?.popViewController(animated: true)
    }

    /// アプリの中の画面を積む。戻ったら onPop を呼ぶ。
    func push<V: View>(_ view: V, onPop: @escaping () -> Void) {
        let controller = ScreenHostingController(rootView: wrap(view))
        controller.onPop = onPop
        nav?.pushViewController(controller, animated: true)
    }
}

private struct QYOBINavigatorKey: EnvironmentKey {
    static let defaultValue: QYOBINavigator? = nil
}

extension EnvironmentValues {
    var qyobiNavigator: QYOBINavigator? {
        get { self[QYOBINavigatorKey.self] }
        set { self[QYOBINavigatorKey.self] = newValue }
    }
}

/// SwiftUIの画面を載せる入れ物。ナビゲーションから外れたら onPop を呼ぶ。
/// 画面はバーの下まで広げ、左上の「<」は出さない（左端スワイプで戻る）。
class ScreenHostingController: UIHostingController<AnyView> {
    var onPop: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        edgesForExtendedLayout = .all
        extendedLayoutIncludesOpaqueBars = true
        navigationItem.hidesBackButton = true
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil {
            onPop?()
            onPop = nil
        }
    }
}

/// 開いたアプリの最初の画面。
final class MiniAppHostingController: ScreenHostingController {
    let appID: String

    init(appID: String, rootView: AnyView) {
        self.appID = appID
        super.init(rootView: rootView)
        navigationItem.hidesBackButton = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

extension View {
    /// `navigationDestination(item:)` の代わり。値が入ったら共通のナビゲーションに画面を積み、戻ったら nil に戻す。
    func qyobiDestination<Item: Hashable, Destination: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        modifier(QYOBIDestination(item: item, destination: destination))
    }
}

private struct QYOBIDestination<Item: Hashable, Destination: View>: ViewModifier {
    @Binding var item: Item?
    let destination: (Item) -> Destination
    @Environment(\.qyobiNavigator) private var navigator

    func body(content: Content) -> some View {
        content.onChange(of: item) { _, value in
            guard let value, let navigator else { return }
            let binding = $item
            navigator.push(destination(value)) {
                if binding.wrappedValue == value { binding.wrappedValue = nil }
            }
        }
    }
}

/// 戻るボタンを隠すと左端スワイプの「戻る」も止まるので、前の画面があるときは効くようにする。
/// 戻るスワイプは左端からだけにする（iOS 26の、画面のどこからでも戻れるスワイプは止める。
/// リストの右スワイプなどを邪魔しないため）。
extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
        if #available(iOS 26, *) {
            interactiveContentPopGestureRecognizer?.isEnabled = false
        }
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        return viewControllers.count > 1
    }

    /// 左端からのスワイプを何より先に見る：ほかのジェスチャー（横スクロール、リストのスワイプなど）は、
    /// 左端スワイプが成り立たなかったときだけ動く。左端以外から始めた指では、左端スワイプはすぐ失敗する。
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === interactivePopGestureRecognizer && viewControllers.count > 1
    }
}
