import Foundation

/// The web sections served by the host at `/ui/?embed=1#/<id>`, and the sidebar items they replace.
enum WebSection {
    static let ids: [SidebarItem: String] = [
        .overview: "apercu", .system: "systeme", .commands: "commandes", .results: "resultats", .runs: "runs",
        .direct: "direct", .diffs: "diffs", .commits: "commits", .modifs: "modifs", .storage: "stockage",
        .jobs: "emploi", .learn: "apprendre",
    ]

    static func item(for id: String) -> SidebarItem? {
        ids.first { $0.value == id }?.key ?? SidebarItem(rawValue: id)
    }

    /// First load of a section: `<host>/ui/?embed=1#/<id>`.
    static func url(for id: String, host: URL) -> URL? {
        guard var components = URLComponents(url: host, resolvingAgainstBaseURL: false) else { return nil }
        components.path = "/ui/"
        components.query = "embed=1"
        components.fragment = "/" + id
        return components.url
    }

    /// The web view replaces the SwiftUI one only when the host serves the UI and JT did not ask for native.
    static func showsWeb(_ item: SidebarItem, available: Bool, forcedNative: Bool) -> Bool {
        available && !forcedNative && ids[item] != nil
    }
}

/// `agentos://section/<id>` (the desktop widget): a known section id and nothing else, no action, no parameter.
enum DeepLink {
    static func section(from url: URL) -> SidebarItem? {
        guard url.scheme?.lowercased() == "agentos", url.host() == "section", url.port == nil, url.user() == nil,
              url.query() == nil, url.fragment() == nil else { return nil }
        let parts = url.path().split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].isEmpty else { return nil }
        return WebSection.item(for: String(parts[1]))
    }
}

/// Scheme, host and port: what the bridge compares, from a WKSecurityOrigin or a URL.
struct WebOrigin: Equatable {
    let scheme: String
    let host: String
    let port: Int

    init(scheme: String, host: String, port: Int) {
        self.scheme = scheme.lowercased()
        self.host = host.lowercased()
        // WebKit reports 0 for the scheme's default port.
        self.port = port != 0 ? port : (self.scheme == "https" ? 443 : 80)
    }

    init?(_ url: URL) {
        guard let scheme = url.scheme, let host = url.host() else { return nil }
        self.init(scheme: scheme, host: host, port: url.port ?? 0)
    }
}

/// Where a navigation of the shared web view may go.
enum WebNavigation: Equatable {
    case allow, external, cancel

    /// Only the host's `/ui/` pages load in place; another web link opens in the default browser; a file
    /// URL (or any other scheme) goes nowhere.
    static func decide(_ url: URL, host: URL) -> WebNavigation {
        if let origin = WebOrigin(url), origin == WebOrigin(host), url.path().hasPrefix("/ui/") { return .allow }
        return ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") ? .external : .cancel
    }
}

/// A control route the web UI may call: the security table of the bridge. Touch ID reasons are written
/// here, never taken from the page; the exemptions are the native app's (deny, tasks, brief edit,
/// conversation turns, pitch answers and verdict).
enum BridgeAction: String, CaseIterable {
    case approve, deny, killSwitchOn, killSwitchOff, breakerReset
    case createTask, taskAction, runCommand
    case saveBrief, validateBrief, deleteBrief
    case openConversation, sendMessage, delegate, promote
    case startPitch, answerPitch, pitchVerdict
    case startScan, runJobRadar
    case learningAnswer, repoPickFeedback

    var reason: String? {
        switch self {
        case .approve: "approuver une demande d'AgentOS"
        case .killSwitchOn: "activer l'arrêt d'urgence"
        case .killSwitchOff: "désactiver l'arrêt d'urgence"
        case .breakerReset: "réarmer le disjoncteur"
        case .runCommand: "lancer une commande AgentOS"
        case .validateBrief: "valider un brief"
        case .deleteBrief: "supprimer un brief"
        case .delegate: "lancer les briefs proposés par la conversation"
        case .promote: "fusionner le travail de la conversation dans sa branche"
        case .startPitch: "lancer une séance de pitch ou d'entretien"
        case .startScan: "lancer l'analyse du stockage"
        case .runJobRadar: "lancer job-radar"
        case .deny, .createTask, .taskAction, .saveBrief, .openConversation, .sendMessage, .answerPitch,
             .pitchVerdict, .learningAnswer, .repoPickFeedback: nil
        }
    }

    var timeout: TimeInterval? {
        switch self {
        case .runCommand, .openConversation, .sendMessage, .delegate, .promote: HostClient.slowCommandTimeout
        case .startPitch, .answerPitch: HostClient.pitchTimeout
        default: nil
        }
    }
}

/// A control call that passed the allowlist: decoded, checked segments and the only query keys allowed.
struct BridgeRequest: Equatable {
    let action: BridgeAction
    let method: String
    let path: String
    let query: [String: String]
}

enum BridgePolicy {
    /// (method, pattern, action); `*` is one path segment. Approvals and the kill switch are told apart
    /// by their query, checked in `authorize`.
    static let routes: [(method: String, pattern: String, action: BridgeAction)] = [
        ("POST", "/api/approvals", .approve),
        ("POST", "/api/killswitch", .killSwitchOn),
        ("POST", "/api/breaker/reset", .breakerReset),
        ("POST", "/api/tasks", .createTask),
        ("POST", "/api/tasks/*/cancel", .taskAction),
        ("POST", "/api/tasks/*/pause", .taskAction),
        ("POST", "/api/tasks/*/resume", .taskAction),
        ("POST", "/api/commands/*", .runCommand),
        ("PUT", "/api/briefs/*", .saveBrief),
        ("POST", "/api/briefs/*/validate", .validateBrief),
        ("DELETE", "/api/briefs/*", .deleteBrief),
        ("POST", "/api/conversations", .openConversation),
        ("POST", "/api/conversations/*/messages", .sendMessage),
        ("POST", "/api/conversations/*/delegate", .delegate),
        ("POST", "/api/conversations/*/promote", .promote),
        ("POST", "/api/pitch/sessions", .startPitch),
        ("POST", "/api/pitch/sessions/*/answer", .answerPitch),
        ("POST", "/api/pitch/sessions/*/verdict", .pitchVerdict),
        ("POST", "/api/optimize/run", .startScan),
        ("POST", "/api/jobsearch/run", .runJobRadar),
        ("POST", "/api/learning/answers", .learningAnswer),
        ("POST", "/api/repo-picks/feedback", .repoPickFeedback),
    ]

    /// Main frame of the configured host only: a sub-frame or another origin never reaches the token.
    static func isTrusted(isMainFrame: Bool, origin: WebOrigin, host: URL) -> Bool {
        isMainFrame && origin == WebOrigin(host)
    }

    static func authorize(method: String, path raw: String) -> BridgeRequest? {
        guard let components = URLComponents(string: raw), components.scheme == nil, components.host == nil,
              components.fragment == nil, let segments = segments(components.percentEncodedPath)
        else { return nil }
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                               uniquingKeysWith: { _, _ in "" })
        guard (components.queryItems?.count ?? 0) == query.count,
              let route = routes.first(where: { $0.method == method && matches(segments, $0.pattern) })
        else { return nil }
        let path = "/" + segments.joined(separator: "/")
        switch route.action {
        case .approve:
            guard query.keys.sorted() == ["approval_id", "decision"], let id = query["approval_id"],
                  isSafeSegment(id), ["approve", "deny"].contains(query["decision"]) else { return nil }
            return BridgeRequest(action: query["decision"] == "approve" ? .approve : .deny,
                                 method: method, path: path, query: query)
        case .killSwitchOn:
            guard query.keys.sorted() == ["state"], let state = query["state"], ["true", "false"].contains(state)
            else { return nil }
            return BridgeRequest(action: state == "true" ? .killSwitchOn : .killSwitchOff,
                                 method: method, path: path, query: query)
        default:
            guard query.isEmpty else { return nil }
            return BridgeRequest(action: route.action, method: method, path: path, query: [:])
        }
    }

    /// Percent-decoded segments under `/api/`; nil on `.`, `..`, an empty segment or a decoded `/`, `\`, `?`, `#`.
    private static func segments(_ encoded: String) -> [String]? {
        guard encoded.hasPrefix("/api/") else { return nil }
        let parts = encoded.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.removingPercentEncoding }
        guard parts.allSatisfy({ $0.map(isSafeSegment) ?? false }) else { return nil }
        return parts.compactMap { $0 }
    }

    private static func isSafeSegment(_ segment: String) -> Bool {
        !segment.isEmpty && segment != "." && segment != ".."
            && !segment.unicodeScalars.contains { "/\\?#%".unicodeScalars.contains($0) || $0.properties.generalCategory == .control }
    }

    private static func matches(_ segments: [String], _ pattern: String) -> Bool {
        let parts = pattern.dropFirst().split(separator: "/").map(String.init)
        return parts.count == segments.count && zip(parts, segments).allSatisfy { $0 == "*" || $0 == $1 }
    }
}

/// What `window.AgentOSBridge.resolve(id, …)` receives.
struct BridgeReply {
    let ok: Bool
    let status: Int
    let json: Any?

    static func refused(_ status: Int, _ detail: String) -> BridgeReply {
        BridgeReply(ok: false, status: status, json: ["detail": detail])
    }

    var payload: [String: Any] { ["ok": ok, "status": status, "json": json ?? NSNull()] }
}

/// The security boundary between the page and the control token: allowlist, read-only mode, Touch ID,
/// one call at a time. The token and Touch ID stay in Swift; the page only gets the host's reply.
final class WebBridge {
    typealias Perform = (BridgeRequest, Data?) async throws(HostError) -> (status: Int, data: Data)

    private let host: URL
    private let readOnly: Bool
    private let verify: (String) async -> Bool
    private let perform: Perform
    private(set) var isBusy = false

    init(host: URL, readOnly: Bool, verify: @escaping (String) async -> Bool, perform: @escaping Perform) {
        self.host = host
        self.readOnly = readOnly
        self.verify = verify
        self.perform = perform
    }

    func control(_ message: [String: Any], isMainFrame: Bool, origin: WebOrigin) async -> BridgeReply {
        guard BridgePolicy.isTrusted(isMainFrame: isMainFrame, origin: origin, host: host),
              let method = message["method"] as? String, let path = message["path"] as? String,
              let request = BridgePolicy.authorize(method: method, path: path)
        else { return .refused(403, "Action non autorisée depuis la page.") }
        guard !readOnly else { return .refused(403, "Mode lecture seule : rien n'a été envoyé.") }
        guard !isBusy else { return .refused(409, "Une action est déjà en cours.") }
        isBusy = true
        defer { isBusy = false }
        let body: Data?
        if let object = message["body"], !(object is NSNull) {
            guard JSONSerialization.isValidJSONObject(object),
                  let data = try? JSONSerialization.data(withJSONObject: object)
            else { return .refused(400, "Corps de requête illisible.") }
            body = data
        } else {
            body = nil
        }
        if let reason = request.action.reason, !(await verify(reason)) {
            return .refused(403, ControlModel.notConfirmed)
        }
        do {
            let (status, data) = try await perform(request, body)
            let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            return BridgeReply(ok: (200..<300).contains(status), status: status, json: json)
        } catch {
            return .refused(0, error.descriptionAfterSend)
        }
    }
}
