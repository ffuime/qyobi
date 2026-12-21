import Combine
import SwiftUI
import WebKit

/// 商品を探すお店
enum WisheepShop: String, Identifiable {
    case amazon
    case rakuten

    var id: String { rawValue }

    var name: String {
        switch self {
        case .amazon: return "Amazon"
        case .rakuten: return "楽天市場"
        }
    }

    /// 商品名が入っていれば検索結果、なければトップページ
    func url(query: String) -> URL {
        // 「+」「&」「/」なども文字として渡す
        let text = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let address: String
        switch self {
        case .amazon:
            address = text.isEmpty ? "https://www.amazon.co.jp/" : "https://www.amazon.co.jp/s?k=\(text)"
        case .rakuten:
            address = text.isEmpty ? "https://www.rakuten.co.jp/" : "https://search.rakuten.co.jp/search/mall/\(text)/"
        }
        return URL(string: address) ?? URL(string: "https://www.rakuten.co.jp/")!
    }

    /// 商品のページかどうか
    static func isProduct(_ url: URL?) -> Bool {
        guard let url, let host = url.host()?.lowercased() else { return false }
        let path = url.path()
        if host == "amazon.co.jp" || host.hasSuffix(".amazon.co.jp") {
            return path.contains("/dp/") || path.contains("/gp/product/") || path.contains("/gp/aw/d/")
        }
        if host == "item.rakuten.co.jp" {
            // /店/商品/。「/店/c/…」はお店の中のカテゴリ
            let parts = path.split(separator: "/")
            return parts.count >= 2 && parts[1] != "c"
        }
        return host == "books.rakuten.co.jp" && path.hasPrefix("/rb/")
    }
}

/// ページから読み取った商品
struct WisheepProduct: Decodable {
    var name: String
    var price: Int?
    var image: String
    var url: String
}

/// お店を開くシート。商品のページで「この商品を取り込む」を押すと追加シートに入る。
struct WisheepBrowser: View {
    let shop: WisheepShop
    let query: String
    let onImport: (WisheepProduct) -> Void

    @StateObject private var model = WisheepBrowserModel()
    @Environment(\.dismiss) private var dismiss
    @State private var reading = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            WisheepWebView(webView: model.webView)
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay(alignment: .top) {
                    if model.isLoading {
                        ProgressView(value: model.progress)
                            .progressViewStyle(.linear)
                            .tint(.wisheep)
                    }
                }
                .navigationTitle(shop.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("閉じる", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("戻る", systemImage: "chevron.left") { model.webView.goBack() }
                            .disabled(!model.canGoBack)
                        Button("進む", systemImage: "chevron.right") { model.webView.goForward() }
                            .disabled(!model.canGoForward)
                    }
                }
                .safeAreaInset(edge: .bottom) { importButton }
                .alert("商品を読み取れませんでした", isPresented: $failed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("ページが開ききってから、もう一度押してください。それでもだめなときは、手で入力してください。")
                }
        }
        .tint(.primary)
        // ページのスクロールで閉じないようにする
        .interactiveDismissDisabled()
        .onAppear { model.start(shop.url(query: query)) }
    }

    private var importButton: some View {
        let ready = WisheepShop.isProduct(model.url)
        return Button(action: read) {
            Text(ready ? "この商品を取り込む" : "商品のページを開いてください")
                .font(.headline)
                .foregroundStyle(ready ? Color(.systemBackground) : Color.secondary)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(.primary)
        .disabled(!ready || reading)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func read() {
        reading = true
        model.readProduct { product in
            reading = false
            if let product {
                onImport(product)
                dismiss()
            } else {
                failed = true
            }
        }
    }
}

private struct WisheepWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

@MainActor
final class WisheepBrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var url: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var progress = 0.0

    let webView: WKWebView
    private var watchers: Set<AnyCancellable> = []

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true

        webView.publisher(for: \.url).sink { [weak self] in self?.url = $0 }.store(in: &watchers)
        webView.publisher(for: \.canGoBack).sink { [weak self] in self?.canGoBack = $0 }.store(in: &watchers)
        webView.publisher(for: \.canGoForward).sink { [weak self] in self?.canGoForward = $0 }.store(in: &watchers)
        webView.publisher(for: \.isLoading).sink { [weak self] in self?.isLoading = $0 }.store(in: &watchers)
        webView.publisher(for: \.estimatedProgress).sink { [weak self] in self?.progress = $0 }.store(in: &watchers)
    }

    func start(_ url: URL) {
        guard webView.url == nil, !webView.isLoading else { return }
        webView.load(URLRequest(url: url))
    }

    func readProduct(_ completion: @escaping (WisheepProduct?) -> Void) {
        webView.evaluateJavaScript(Self.script) { result, _ in
            guard let text = result as? String,
                  let product = try? JSONDecoder().decode(WisheepProduct.self, from: Data(text.utf8)),
                  !product.name.isEmpty || !product.image.isEmpty else {
                completion(nil)
                return
            }
            completion(product)
        }
    }

    // MARK: 移動

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let target = navigationAction.request.url, let scheme = target.scheme?.lowercased() else {
            decisionHandler(.cancel)
            return
        }
        // お店のアプリを開くためのURL（独自のスキーム）は開かない
        guard ["https", "http", "about", "data", "blob"].contains(scheme) else {
            decisionHandler(.cancel)
            return
        }
        // 別のドメインへのリンクは、お店のアプリに切り替わらないよう自分で読み込む
        if navigationAction.navigationType == .linkActivated,
           navigationAction.targetFrame?.isMainFrame == true,
           scheme == "https",
           target.host() != webView.url?.host() {
            decisionHandler(.cancel)
            webView.load(navigationAction.request)
            return
        }
        decisionHandler(.allow)
    }

    /// 新しいタブで開くリンクも、同じ画面で開く
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let scheme = navigationAction.request.url?.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: 読み取り

    /// 商品名・価格・画像・URLをページから読む。
    /// 楽天は構造化データ（JSON-LDのProduct）、Amazonは商品ページの要素から。サイトの作りが変わったらここを直す。
    private static let script = #"""
    (function () {
      const clean = s => String(s == null ? '' : s).replace(/\s+/g, ' ').trim();
      const first = list => {
        for (const s of list) for (const e of document.querySelectorAll(s)) {
          const t = clean(e.textContent);
          if (t) return t;
        }
        return '';
      };
      const meta = p => {
        const e = document.querySelector('meta[property="' + p + '"],meta[name="' + p + '"]');
        return e ? clean(e.content) : '';
      };
      const number = s => {
        const half = clean(s).replace(/[０-９]/g, c => String.fromCharCode(c.charCodeAt(0) - 0xFEE0));
        const m = half.match(/\d[\d,，]*/);
        return m ? parseInt(m[0].replace(/[,，]/g, ''), 10) : null;
      };
      const out = { name: '', price: null, image: '', url: location.origin + location.pathname };

      if (location.hostname.endsWith('amazon.co.jp')) {
        const asin = location.pathname.match(/\/(?:dp|gp\/product|gp\/aw\/d)\/([A-Z0-9]{10})/i);
        if (asin) out.url = 'https://www.amazon.co.jp/dp/' + asin[1];
        out.name = first(['#productTitle', '#title', '#ebooksProductTitle']);

        const boxes = ['#corePriceDisplay_mobile_feature_div', '#corePriceDisplay_desktop_feature_div',
          '#corePrice_feature_div', '#corePrice_desktop', '#apex_desktop', '#apex_mobile', '#buybox'];
        for (const box of boxes) {
          if (out.price != null) break;
          for (const e of document.querySelectorAll(box + ' .a-price:not(.a-text-price)')) {
            for (const s of ['.a-offscreen', '.a-price-whole']) {
              const part = e.querySelector(s);
              if (out.price == null && part) out.price = number(part.textContent);
            }
            if (out.price != null) break;
          }
        }
        if (out.price == null) {
          out.price = number(first(['#kindle-price', '#priceblock_ourprice', '#price', '#price_inside_buybox']));
        }

        const img = document.querySelector('#landingImage, #main-image, #imgBlkFront, #ebooksImgBlkFront, #imgTagWrapperId img, #image-block img');
        if (img) {
          out.image = img.getAttribute('data-old-hires') || '';
          if (!out.image) {
            try {
              const sizes = JSON.parse(img.getAttribute('data-a-dynamic-image') || '{}');
              out.image = Object.keys(sizes).sort((a, b) => sizes[b][0] - sizes[a][0])[0] || '';
            } catch (e) {}
          }
          if (!out.image && /^https/.test(img.src)) out.image = img.src;
        }
      } else {
        let product = null;
        for (const s of document.querySelectorAll('script[type="application/ld+json"]')) {
          try {
            const root = JSON.parse(s.textContent);
            const list = [].concat(root, root['@graph'] || []);
            product = product || list.find(x => x && [].concat(x['@type']).includes('Product'));
          } catch (e) {}
        }
        if (product) {
          out.name = clean(product.name);
          const img = [].concat(product.image || [])[0];
          out.image = clean((img && img.url) || img);
          const offer = [].concat(product.offers || [])[0];
          if (offer) out.price = number(offer.price != null ? offer.price : offer.lowPrice);
        }
        if (out.price == null) out.price = number(first(['#itemPrice', '[itemprop="price"]']));
      }

      if (!out.name) out.name = meta('og:title') || clean(document.title);
      if (!out.image) out.image = meta('og:image');
      // 楽天は「【楽天市場】商品名 | 店の名前」から商品名だけにする
      if (location.hostname.endsWith('rakuten.co.jp')) {
        out.name = out.name.replace(/^【楽天市場】/, '').replace(/\s+[|｜]\s+[^|｜]*$/, '').trim();
      }
      out.image = out.image.replace(/^\/\//, 'https://').replace(/^http:/, 'https:');
      return JSON.stringify(out);
    })()
    """#
}
