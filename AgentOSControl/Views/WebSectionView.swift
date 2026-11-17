import AppKit
import SwiftUI

/// A web section: the shared web view, put in a fresh container each time so that SwiftUI dismantling the
/// previous section after building the next one cannot take the web view away.
struct WebSectionView: NSViewRepresentable {
    let shell: WebShell
    let section: String

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        let webView = shell.webView
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if shell.webView.superview !== container {
            shell.webView.removeFromSuperview()
            shell.webView.frame = container.bounds
            container.addSubview(shell.webView)
        }
        shell.show(section)
    }

    static func dismantleNSView(_ container: NSView, coordinator: ()) {
        container.subviews.forEach { $0.removeFromSuperview() }
    }
}
