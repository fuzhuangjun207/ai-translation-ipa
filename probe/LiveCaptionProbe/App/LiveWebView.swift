import SwiftUI
import WebKit

/// Live platforms loaded INSIDE this app (WKWebView), never by
/// jumping to the platform app or an external browser.
enum LivePlatform: String, CaseIterable, Identifiable {
    case douyin = "抖音直播"
    case kuaishou = "快手直播"
    case bilibili = "B站直播"
    var id: String { rawValue }
    var url: URL {
        switch self {
        case .douyin: return URL(string: "https://live.douyin.com/")!
        case .kuaishou: return URL(string: "https://live.kuaishou.com/")!
        case .bilibili: return URL(string: "https://live.bilibili.com/")!
        }
    }
    var icon: String {
        switch self {
        case .douyin: return "play.circle.fill"
        case .kuaishou: return "video.fill"
        case .bilibili: return "tv.fill"
        }
    }
}

final class LiveWebModel: ObservableObject {
    @Published var status = "未选择平台"
    @Published var currentURL = ""
    @Published var blockedScheme = ""
    @Published var platform: LivePlatform?
    weak var webView: WKWebView?

    func open(_ p: LivePlatform) {
        platform = p
        status = "正在软件内打开\(p.rawValue)…"
        webView?.load(URLRequest(url: p.url))
    }
    func reload() { webView?.reload() }
    func goBack() { if webView?.canGoBack == true { webView?.goBack() } }
    func pauseVideos() {
        webView?.evaluateJavaScript(
            "document.querySelectorAll('video').forEach(v=>v.pause())",
            completionHandler: nil)
        status = "已暂停页面视频"
    }
    func resumeVideos() {
        webView?.evaluateJavaScript(
            "document.querySelectorAll('video').forEach(v=>v.play())",
            completionHandler: nil)
        status = "已恢复页面视频"
    }
    func stop() {
        webView?.load(URLRequest(url: URL(string: "about:blank")!))
        status = "已停止"
        platform = nil
    }
}

struct LiveWebView: UIViewRepresentable {
    @ObservedObject var model: LiveWebModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default() // keep platform login session in-app
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        // Mobile Safari UA: desktop UA makes live sites serve PC pages
        // that often force app download on phones.
        webView.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 " +
            "Mobile/15E148 Safari/604.1"
        model.webView = webView
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let model: LiveWebModel
        init(model: LiveWebModel) { self.model = model }

        // Block jumps to platform apps (douyin://, snssdk://, kwai://,
        // bilibili://, itms-apps:// ...). Staying in-app is the point;
        // every blocked attempt is surfaced in the UI as evidence of
        // platform restriction instead of silently leaving the app.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  let scheme = url.scheme?.lowercased() else {
                decisionHandler(.allow); return
            }
            if ["http", "https", "about", "blob", "data"].contains(scheme) {
                decisionHandler(.allow)
            } else {
                DispatchQueue.main.async {
                    self.model.blockedScheme = scheme
                    self.model.status = "平台试图跳转外部App（\(scheme)://），已拦截，留在软件内"
                }
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.status = "页面加载中…"
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.currentURL = webView.url?.absoluteString ?? ""
            model.status = "页面已在软件内打开，可登录/搜索/选直播间"
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            model.status = "加载失败：\(error.localizedDescription)"
        }
        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            model.status = "加载失败：\(error.localizedDescription)"
        }

        // target=_blank links load in the same in-app web view.
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil,
               let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
