import UIKit
import WebKit

/* The app is the web client in a web view, with what a browser cannot give it:
   the mic and camera without a prompt per session, links that open outside,
   and the page drawn edge to edge so its own safe-area insets line up.

   The page loads from its real address, not a bundled copy: the origin has to
   be the real one so localStorage, the service worker and the backend session
   behave exactly as in Safari. If the first load fails with no network, the
   bundled copy opens instead so the app still starts. */
final class WebViewController: UIViewController {

    private let live = URL(string: "https://mxdall.github.io/hush-app/")!
    private var webView: WKWebView!

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .default()

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        view.addSubview(webView)

        /* Full bleed: the page draws its own insets with env(safe-area-inset-*),
           so the web view runs edge to edge behind the notch and the bar. */
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        webView.load(URLRequest(url: live, cachePolicy: .useProtocolCachePolicy))
    }

    private func loadBundled() {
        guard let index = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else { return }
        webView.loadFileURL(index, allowingReadAccessTo: index.deletingLastPathComponent())
    }
}

extension WebViewController: WKUIDelegate {

    /* A page that asks for the mic or the camera gets it from us, and iOS asks
       the person once per app rather than once per page. */
    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "ok", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "ok", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }
}

extension WebViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let offline = (error as NSError).code == NSURLErrorNotConnectedToInternet
            || (error as NSError).code == NSURLErrorCannotFindHost
        if offline { loadBundled() }
    }

    /* Anything that is not the app itself opens where it belongs. */
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
        let same = url.host == live.host
        if navigationAction.targetFrame == nil || (!same && navigationAction.navigationType == .linkActivated) {
            UIApplication.shared.open(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }
}
