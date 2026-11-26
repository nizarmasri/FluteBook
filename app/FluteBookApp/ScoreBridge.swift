import SwiftUI
import WebKit

/// Owns the score WKWebView (created once per piece) and the Swift <-> JS bridge.
@MainActor
final class ScoreBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    var onSize: ((_ w: Double, _ h: Double, _ spread: Int, _ mode: String) -> Void)?
    var onTapNote: ((String) -> Void)?
    var onVisible: (([Int]) -> Void)?
    var onReady: ((Int) -> Void)?
    private(set) var loaded = false
    private var pending: [String] = []

    override init() {
        let config = WKWebViewConfiguration()
        let controller = WKUserContentController()
        config.userContentController = controller
        config.suppressesIncrementalRendering = false
        if #available(macOS 14.0, *) { config.preferences.inactiveSchedulingPolicy = .none }   // no throttling when not key
        webView = WKWebView(frame: .init(x: 0, y: 0, width: 800, height: 600), configuration: config)
        super.init()
        controller.add(WeakHandler(self), name: "fb")
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        if let url = Bundle.main.url(forResource: "score", withExtension: "html", subdirectory: "Web") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let type = m["type"] as? String else { return }
        switch type {
        case "loaded":
            loaded = true
            for js in pending { webView.evaluateJavaScript(js) }
            pending.removeAll()
            call("fb.measure()")
        case "size":
            let w = (m["w"] as? NSNumber)?.doubleValue ?? 0, h = (m["h"] as? NSNumber)?.doubleValue ?? 0
            if w > 50 && h > 50 { onSize?(w, h, (m["spread"] as? NSNumber)?.intValue ?? 1, m["mode"] as? String ?? "spread") }
        case "tapNote": if let id = m["id"] as? String { onTapNote?(id) }
        case "visible", "ready":
            if let v = m["visible"] as? [NSNumber] { onVisible?(v.map(\.intValue)) }
            if type == "ready", let n = (m["pages"] as? NSNumber)?.intValue { onReady?(n) }
        default: break
        }
    }

    func call(_ js: String) {
        if loaded { webView.evaluateJavaScript(js) } else { pending.append(js) }
    }

    func evaluate(_ js: String) async -> Any? {
        try? await webView.evaluateJavaScript(js)
    }

    static func json(_ v: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed]) else { return "null" }
        return String(data: d, encoding: .utf8) ?? "null"
    }

    func setMode(_ mode: String) { call("fb.setMode(\(Self.json(mode)))") }
    func setPages(_ pages: [String], mode: String, spread: Int) { call("fb.setPages(\(Self.json(pages)), \(Self.json(mode)), \(spread))") }
    func highlight(_ id: String?, page: Int?) { call("fb.highlight(\(Self.json(id ?? NSNull())), \(page.map(String.init) ?? "null"))") }
    func markStart(_ id: String?) { call("fb.markStart(\(Self.json(id ?? NSNull())))") }
    func turn(_ delta: Int) { call("fb.turn(\(delta))") }
    func goto(page: Int) { call("fb.goto(\(page))") }
    func remeasure() { call("fb.measure()") }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.navigationType == .other || action.request.url?.isFileURL == true ? .allow : .cancel
    }
}

private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ t: any WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}

struct ScoreWebView: NSViewRepresentable {
    let bridge: ScoreBridge
    func makeNSView(context: Context) -> WKWebView { bridge.webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
