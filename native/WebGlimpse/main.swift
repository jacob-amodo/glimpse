// web-glimpse: shows a web page or local file, restyled with custom CSS.
// Content: {"url": "https://..."} or {"file": "/absolute/path"}, plus
// {"css": "..."} (validated by Glimpse.Kinds.Web).
//
// The page loads before the window appears, so a failed load is reported as
// an error and the custom CSS is applied before anything is drawn. A page
// still loading after `loadWait` is shown anyway.

import AppKit
import WebKit

struct WebContent: Decodable {
    let url: String?
    let file: String?
    let css: String?
}

/// Pages have no natural size; this is the default before fitting the screen.
private let defaultSize = NSSize(width: 1024, height: 768)

/// Under the daemon's 5 s ready timeout.
private let loadWait: TimeInterval = 4

/// Records how the first load ended.
private final class LoadWatcher: NSObject, WKNavigationDelegate {
    var finished = false
    var failure: String?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finished = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failure = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        failure = error.localizedDescription
    }
}

/// A user script that appends `css` as the last style element, so it wins
/// ties with the page's own styles.
private func styleScript(_ css: String) throws -> WKUserScript {
    guard let literal = String(data: try JSONEncoder().encode(css), encoding: .utf8) else {
        throw GlimpseError("cannot encode css")
    }
    let source = """
        (function () {
          var style = document.createElement('style');
          style.id = 'glimpse-style';
          style.textContent = \(literal);
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    return WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
}

private let watcher = LoadWatcher()

GlimpseHost.run(WebContent.self) { content in
    let configuration = WKWebViewConfiguration()
    if let css = content.css, !css.isEmpty {
        configuration.userContentController.addUserScript(try styleScript(css))
    }

    let view = WKWebView(frame: NSRect(origin: .zero, size: defaultSize), configuration: configuration)
    view.navigationDelegate = watcher

    let target: String
    if let file = content.file {
        let url = URL(fileURLWithPath: file)
        target = file
        view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    } else if let string = content.url, let url = URL(string: string) {
        target = string
        view.load(URLRequest(url: url))
    } else {
        throw GlimpseError("no url or file to show")
    }

    let deadline = Date().addingTimeInterval(loadWait)
    while !watcher.finished, watcher.failure == nil, Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    if let failure = watcher.failure {
        throw GlimpseError("cannot load \(target): \(failure)")
    }

    return GlimpseContent(view: view, naturalSize: defaultSize)
}
