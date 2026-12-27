import SwiftUI
import WebKit

/// The Yerba orb animation (bundled orb.html: CSS + WebGL shader from the
/// Yerba animation source) in a WKWebView. Hold gestures on the sphere are
/// bridged to Swift; state changes are pushed back into the page.
struct OrbView: UIViewRepresentable {
    var state: String                 // idle|ready|listening|generating|speaking|error
    var detail: String = ""
    var onHoldStart: () -> Void
    var onHoldEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "yerba")
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        if let url = Bundle.main.url(forResource: "orb", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        context.coordinator.web = web
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        let js = "window.yerbaSetState && yerbaSetState(\(Self.jsString(state)), \(Self.jsString(detail)))"
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    static func jsString(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [s])
        return String(decoding: data, as: UTF8.self).dropFirst().dropLast().description
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: OrbView
        weak var web: WKWebView?
        init(_ parent: OrbView) { self.parent = parent }
        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let m = message.body as? String else { return }
            DispatchQueue.main.async {
                if m == "holdStart" { self.parent.onHoldStart() }
                if m == "holdEnd" { self.parent.onHoldEnd() }
            }
        }
    }
}
