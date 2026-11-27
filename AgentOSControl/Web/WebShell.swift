import AppKit
import Observation
import os
import WebKit

/// The one web view shared by every web section, kept alive across section changes: switching section
/// asks the page to `show` it instead of reloading.
@Observable
final class WebShell: NSObject {
    let host: URL
    let forcedNative: Bool
    /// `GET /ui/index.html` answered 200 at the last check; false until then, so the native views show.
    private(set) var isAvailable = false

    /// Set by MainView: select a sidebar item.
    @ObservationIgnored var onSelect: (SidebarItem) -> Void = { _ in }

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private let client: HostClient
    @ObservationIgnored private let bridge: WebBridge
    @ObservationIgnored private var shown: String?
    /// A page to open with the next `show` of its section (`journal/graphes`, from a deep link).
    @ObservationIgnored var pendingRoute: String?
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private let logger = Logger(subsystem: "com.jeantreves.agentoscontrol", category: "web")

    init(settings: AppSettings, client: HostClient, presence: HumanPresence) {
        host = settings.hostURL
        forcedNative = settings.nativeSections
        self.client = client
        bridge = WebBridge(
            host: settings.hostURL, readOnly: settings.readOnly, verify: { await presence.verify($0) },
            perform: { (request, body) async throws(HostError) in
                try await client.control(method: request.method, path: request.path, query: request.query,
                                         body: body, timeout: request.action.timeout)
            })
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(MessageProxy(self), contentWorld: .page, name: "agentos")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if DEBUG
        webView.isInspectable = true
        #endif
    }

    func showsWeb(_ item: SidebarItem) -> Bool {
        WebSection.showsWeb(item, available: isAvailable, forcedNative: forcedNative)
    }

    /// At launch and whenever the host comes back.
    func probe() async {
        isAvailable = await client.webUIAvailable()
    }

    func show(_ id: String) {
        let route = pendingRoute.flatMap { $0.hasPrefix(id + "/") ? $0 : nil }
        if route != nil { pendingRoute = nil }
        // The section already on screen, maybe on one of its pages: left as it is.
        let onScreen = shown == id || (shown?.hasPrefix(id + "/") ?? false)
        guard route != nil || !onScreen || !hasLoaded else { return }
        let target = route ?? id
        shown = target
        if hasLoaded && !webView.isLoading {
            webView.callAsyncJavaScript("window.AgentOSBridge.show(section)", arguments: ["section": target],
                                        in: nil, in: .page) { [logger] result in
                if case .failure(let error) = result {
                    logger.error("show failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            return
        }
        guard let url = WebSection.url(for: target, host: host) else { return }
        hasLoaded = true
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    /// Rafraîchir: the page reloads from the host and comes back on the section its hash names.
    func reload() {
        guard hasLoaded else { return }
        webView.reloadFromOrigin()
    }

    fileprivate func receive(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        let origin = message.frameInfo.securityOrigin
        let webOrigin = WebOrigin(scheme: origin.protocol, host: origin.host, port: origin.port)
        guard BridgePolicy.isTrusted(isMainFrame: message.frameInfo.isMainFrame, origin: webOrigin, host: host)
        else { return }
        switch kind {
        case "control":
            let id = body["id"]
            Task {
                let reply = await bridge.control(body, isMainFrame: message.frameInfo.isMainFrame, origin: webOrigin)
                resolve(id, reply)
            }
        case "navigate":
            guard let section = body["section"] as? String, let item = WebSection.item(for: section) else { return }
            if WebSection.ids[item] == section { shown = section }  // the page is already there
            onSelect(item)
        case "native":
            switch body["name"] as? String {
            case "briefs": onSelect(.briefs)
            case "approvals": onSelect(.approvals)
            default: break
            }
        default: break
        }
    }

    private func resolve(_ id: Any?, _ reply: BridgeReply) {
        // The page's id goes back as it came: a string or a number, nothing else.
        guard let id = (id as? String).map({ $0 as Any }) ?? (id as? NSNumber).map({ $0 as Any }) else { return }
        webView.callAsyncJavaScript("window.AgentOSBridge.resolve(id, reply)", arguments: ["id": id, "reply": reply.payload],
                                    in: nil, in: .page) { _ in }
    }
}

extension WebShell: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        switch WebNavigation.decide(url, host: host, mainFrame: action.targetFrame?.isMainFrame ?? true) {
        case .allow: return .allow
        case .external:
            if action.navigationType == .linkActivated || action.targetFrame == nil { NSWorkspace.shared.open(url) }
            return .cancel
        case .cancel: return .cancel
        }
    }

    /// `target="_blank"`: never a second web view; a web link goes to the default browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, WebNavigation.decide(url, host: host) != .cancel {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    /// A failed load is retried by the next `show`.
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { hasLoaded = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        hasLoaded = false
    }
}

/// WKUserContentController retains its handlers: a weak hop avoids a cycle with the shell.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    weak var shell: WebShell?
    init(_ shell: WebShell) { self.shell = shell }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        shell?.receive(message)
    }
}
