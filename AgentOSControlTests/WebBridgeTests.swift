import AppKit
import Foundation
import Testing
@testable import AgentOSControl

@MainActor @Suite struct WebBridgeTests {
    private let host = URL(string: "http://127.0.0.1:3107")!
    private let local = WebOrigin(scheme: "http", host: "127.0.0.1", port: 3107)

    /// Every route the app sends today, with its action and whether Touch ID is asked.
    @Test(arguments: [
        ("POST", "/api/approvals?approval_id=a1&decision=approve", BridgeAction.approve, true),
        ("POST", "/api/approvals?approval_id=a1&decision=deny", .deny, false),
        ("POST", "/api/killswitch?state=true", .killSwitchOn, true),
        ("POST", "/api/killswitch?state=false", .killSwitchOff, true),
        ("POST", "/api/breaker/reset", .breakerReset, true),
        ("POST", "/api/tasks", .createTask, false),
        ("POST", "/api/tasks/t1/cancel", .taskAction, false),
        ("POST", "/api/tasks/t1/pause", .taskAction, false),
        ("POST", "/api/tasks/t1/resume", .taskAction, false),
        ("POST", "/api/commands/passover", .runCommand, true),
        ("PUT", "/api/briefs/2026-11-17-x", .saveBrief, false),
        ("POST", "/api/briefs/2026-11-17-x/validate", .validateBrief, true),
        ("DELETE", "/api/briefs/2026-11-17-x", .deleteBrief, true),
        ("POST", "/api/conversations", .openConversation, false),
        ("POST", "/api/conversations/c1/messages", .sendMessage, false),
        ("POST", "/api/conversations/c1/delegate", .delegate, true),
        ("POST", "/api/conversations/c1/promote", .promote, true),
        ("POST", "/api/optimize/run", .startScan, true),
        ("POST", "/api/jobsearch/run", .runJobRadar, true),
        ("POST", "/api/learning/answers", .learningAnswer, false),
        ("POST", "/api/repo-picks/feedback", .repoPickFeedback, false),
        ("POST", "/api/learning/tutor", .learningTutor, false),
        ("POST", "/api/storage/clean/cache-npm", .storageClean, true),
        ("POST", "/api/storage/trash", .storageTrash, true),
        ("POST", "/api/labs/open", .labsOpen, false),
        ("POST", "/api/labs/grade", .labsGrade, false),
        ("POST", "/api/labs/solution", .labsSolution, false),
        ("POST", "/api/jobsearch/tracker", .trackOffer, false),
        ("POST", "/api/jobsearch/tracker/status", .trackStatus, false),
        ("PUT", "/api/jobsearch/contacts", .saveContactNote, false),
        ("POST", "/api/jobsearch/tailor", .tailorCV, true),
    ])
    func acceptsEachKnownAction(method: String, path: String, action: BridgeAction, touchID: Bool) {
        let request = BridgePolicy.authorize(method: method, path: path)
        #expect(request?.action == action)
        #expect((action.reason != nil) == touchID)
    }

    @Test(arguments: [
        ("POST", "/api/unknown"), ("GET", "/api/killswitch?state=true"), ("DELETE", "/api/tasks"),
        ("POST", "/api/commands/../killswitch"), ("POST", "/api/commands/%2e%2e/killswitch"),
        ("POST", "/api/commands/a%2Fb"), ("POST", "/api/commands/"), ("POST", "/api/commands//x"),
        ("POST", "http://evil.test/api/breaker/reset"), ("POST", "/api/breaker/reset?x=1"),
        ("POST", "/api/killswitch?state=maybe"), ("POST", "/api/approvals?approval_id=a1"),
        ("POST", "/api/approvals?approval_id=a1&decision=approve&decision=deny"), ("POST", "/ui/index.html"),
        ("POST", "/api/breaker/reset#x"),
        ("POST", "/api/learning/answers/x"), ("POST", "/api/learning"), ("GET", "/api/learning/answers"),
        ("POST", "/api/learning/answers?id=1"), ("POST", "/api/repo-picks/feedback/../x"),
        ("POST", "/api/repo-picks"), ("PUT", "/api/repo-picks/feedback"),
        ("POST", "/api/storage/clean"), ("POST", "/api/storage/clean/a/b"), ("POST", "/api/storage/clean/%2e%2e"),
        ("POST", "/api/storage/trash?path=/etc"), ("GET", "/api/storage/trash"), ("POST", "/api/labs/grade/x"),
        ("POST", "/api/jobsearch/tracker/x"), ("GET", "/api/jobsearch/tracker"),
        ("PUT", "/api/jobsearch/contacts/Roche"), ("POST", "/api/jobsearch/tailor?url=x"),
    ])
    func rejectsAnythingElse(method: String, path: String) {
        #expect(BridgePolicy.authorize(method: method, path: path) == nil)
    }

    @Test func reasonsAreWrittenInSwift() {
        #expect(BridgeAction.allCases.compactMap(\.reason).allSatisfy { !$0.isEmpty })
        #expect(BridgeAction.killSwitchOn.reason == "activer l'arrêt d'urgence")
    }

    @Test func trustsOnlyTheHostsMainFrame() {
        #expect(BridgePolicy.isTrusted(isMainFrame: true, origin: local, host: host))
        #expect(!BridgePolicy.isTrusted(isMainFrame: false, origin: local, host: host))
        #expect(!BridgePolicy.isTrusted(isMainFrame: true, origin: WebOrigin(scheme: "http", host: "127.0.0.1", port: 8080), host: host))
        #expect(!BridgePolicy.isTrusted(isMainFrame: true, origin: WebOrigin(scheme: "https", host: "evil.test", port: 0), host: host))
    }

    // MARK: The bridge

    private final class Calls {
        var reasons: [String] = []
        var sent: [BridgeRequest] = []
    }

    private func bridge(readOnly: Bool = false, present: Bool = true, calls: Calls) -> WebBridge {
        WebBridge(host: host, readOnly: readOnly, verify: { reason in
            calls.reasons.append(reason)
            return present
        }, perform: { (request, _) async throws(HostError) in
            calls.sent.append(request)
            return (200, Data(#"{"ok":true}"#.utf8))
        })
    }

    @Test func aControlCallAsksTouchIDThenRelaysTheHostReply() async {
        let calls = Calls()
        let reply = await bridge(calls: calls).control(
            ["kind": "control", "method": "POST", "path": "/api/breaker/reset"], isMainFrame: true, origin: local)
        #expect(reply.ok && reply.status == 200)
        #expect(calls.reasons == ["réarmer le disjoncteur"])
        #expect(calls.sent.map(\.path) == ["/api/breaker/reset"])
    }

    @Test func denyingAnApprovalNeedsNoTouchID() async {
        let calls = Calls()
        let reply = await bridge(present: false, calls: calls).control(
            ["method": "POST", "path": "/api/approvals?approval_id=a1&decision=deny"], isMainFrame: true, origin: local)
        #expect(reply.ok && calls.reasons.isEmpty)
        #expect(calls.sent.first?.query == ["approval_id": "a1", "decision": "deny"])
    }

    @Test func refusedTouchIDSendsNothing() async {
        let calls = Calls()
        let reply = await bridge(present: false, calls: calls).control(
            ["method": "POST", "path": "/api/killswitch?state=true"], isMainFrame: true, origin: local)
        #expect(!reply.ok && reply.status == 403 && calls.sent.isEmpty)
    }

    @Test func readOnlyBlocksEveryControlCall() async {
        let calls = Calls()
        for path in ["/api/approvals?approval_id=a1&decision=deny", "/api/tasks", "/api/breaker/reset"] {
            let reply = await bridge(readOnly: true, calls: calls).control(
                ["method": "POST", "path": path], isMainFrame: true, origin: local)
            #expect(reply.status == 403)
        }
        #expect(calls.sent.isEmpty && calls.reasons.isEmpty)
    }

    @Test func foreignOriginOrSubFrameIsRefusedBeforeTouchID() async {
        let calls = Calls()
        let message: [String: Any] = ["method": "POST", "path": "/api/breaker/reset"]
        let sub = await bridge(calls: calls).control(message, isMainFrame: false, origin: local)
        let foreign = await bridge(calls: calls).control(
            message, isMainFrame: true, origin: WebOrigin(scheme: "https", host: "evil.test", port: 0))
        #expect(sub.status == 403 && foreign.status == 403)
        #expect(calls.sent.isEmpty && calls.reasons.isEmpty)
    }

    @Test func oneControlCallAtATime() async {
        let calls = Calls()
        var bridge: WebBridge!
        var inner: BridgeReply?
        bridge = WebBridge(host: host, readOnly: false, verify: { _ in true }, perform: { (request, _) async throws(HostError) in
            calls.sent.append(request)
            inner = await bridge.control(["method": "POST", "path": "/api/tasks"], isMainFrame: true, origin: self.local)
            return (200, Data("{}".utf8))
        })
        let outer = await bridge.control(["method": "POST", "path": "/api/tasks"], isMainFrame: true, origin: local)
        #expect(outer.ok && inner?.status == 409 && calls.sent.count == 1)
        #expect(!bridge.isBusy)
    }

    // MARK: Deep links

    @Test func deepLinkOpensOnlyAKnownSection() {
        let link = { (text: String) in DeepLink.section(from: URL(string: text)!) }
        #expect(link("agentos://section/apprendre") == .learn)
        #expect(link("agentos://section/emploi") == .jobs)
        #expect(link("agentos://section/approvals") == .approvals)
        #expect(link("agentos://section/nope") == nil)
        #expect(link("agentos://section/apprendre/x") == .learn)
        #expect(link("agentos://section/approvals/x") == nil)  // a native section has no pages
        #expect(link("agentos://section/journal/a/b/c") == nil)
        #expect(link("agentos://section/journal/Graphes") == nil)
        #expect(link("agentos://section/") == nil)
        #expect(link("agentos://section") == nil)
        #expect(link("agentos://action/apprendre") == nil)
        #expect(link("agentos://section/apprendre?run=1") == nil)
        #expect(link("agentos://section/apprendre#x") == nil)
        #expect(link("http://section/apprendre") == nil)
    }

    @Test func deepLinkAcceptsSluggedSidebarNames() {
        let link = { (text: String) in DeepLink.section(from: URL(string: text)!) }
        // Hub names (slugged sidebar titles; resolve to their first page)
        #expect(link("agentos://section/apercu") == .overview)
        #expect(link("agentos://section/commandes") == .commands)
        #expect(link("agentos://section/taches") == .tasks)
        #expect(link("agentos://section/traces") == .traces)
        #expect(link("agentos://section/postgresql") == .postgres)
        #expect(link("agentos://section/agents") == .agents)
        #expect(link("agentos://section/direct") == .direct)
        #expect(link("agentos://section/code") == .diffs)  // Code hub's first page
        // Tab names (slugged)
        #expect(link("agentos://section/briefs") == .briefs)
        #expect(link("agentos://section/en-cours") == .diffs)
        #expect(link("agentos://section/fil-en-direct") == .modifs)
        #expect(link("agentos://section/approbations") == .approvals)
        #expect(link("agentos://section/runs") == .runs)
        #expect(link("agentos://section/resultats") == .results)
        #expect(link("agentos://section/veille-emploi") == .jobs)
        // rawValue ids still work
        #expect(link("agentos://section/overview") == .overview)
        #expect(link("agentos://section/diffs") == .diffs)
    }

    @Test func deepLinkCarriesAPageOfAWebSection() {
        let target = { (text: String) in DeepLink.target(from: URL(string: text)!) }
        #expect(target("agentos://section/journal/graphes") == DeepLink.Target(item: .journal, route: "journal/graphes"))
        #expect(target("agentos://section/memory/x-1") == DeepLink.Target(item: .memory, route: "memoire/x-1"))
        #expect(target("agentos://section/veille") == DeepLink.Target(item: .veille, route: nil))
        #expect(target("agentos://section/traces") == DeepLink.Target(item: .traces, route: nil))
        #expect(target("agentos://section/journal/..") == nil)
    }

    @MainActor @Test func aDeepLinkBeforeTheWindowWaitsForIt() {
        let delegate = AppDelegate()
        var opened: [SidebarItem] = []
        delegate.application(NSApplication.shared, open: [URL(string: "agentos://section/apprendre")!])
        delegate.openSection = { opened.append($0.item) }
        delegate.application(NSApplication.shared, open: [URL(string: "agentos://section/zzz")!])
        #expect(opened == [.learn])
    }

    // MARK: Sections

    @Test func sectionURLsAndMapping() {
        #expect(WebSection.url(for: "apercu", host: host)?.absoluteString == "http://127.0.0.1:3107/ui/?embed=1#/apercu")
        #expect(Set(WebSection.ids.values) == ["apercu", "systeme", "commandes", "resultats", "runs", "direct",
                                               "diffs", "commits", "modifs", "stockage", "emploi", "apprendre",
                                               "memoire", "journal", "veille", "traces", "agents", "postgres"])
        #expect(WebSection.url(for: "agents", host: host)?.absoluteString == "http://127.0.0.1:3107/ui/?embed=1#/agents")
        #expect(WebSection.item(for: "emploi") == .jobs && WebSection.item(for: "briefs") == .briefs)
        #expect(WebSection.item(for: "nope") == nil)
        #expect(WebSection.item(for: "apprendre") == .learn)
        #expect(WebSection.url(for: "apprendre", host: host)?.absoluteString == "http://127.0.0.1:3107/ui/?embed=1#/apprendre")
        for native in [SidebarItem.approvals, .tasks, .conversation, .wiki, .briefs] {
            #expect(WebSection.ids[native] == nil)
        }
    }

    @Test func fallbackDecision() {
        #expect(WebSection.showsWeb(.overview, available: true, forcedNative: false))
        #expect(!WebSection.showsWeb(.overview, available: false, forcedNative: false))
        #expect(!WebSection.showsWeb(.overview, available: true, forcedNative: true))
        #expect(!WebSection.showsWeb(.approvals, available: true, forcedNative: false))
    }

    @Test func navigationStaysOnTheHostsUI() {
        #expect(WebNavigation.decide(URL(string: "http://127.0.0.1:3107/ui/?embed=1#/runs")!, host: host) == .allow)
        #expect(WebNavigation.decide(URL(string: "http://127.0.0.1:3107/api/health")!, host: host) == .external)
        #expect(WebNavigation.decide(URL(string: "https://github.com/x")!, host: host) == .external)
        #expect(WebNavigation.decide(URL(string: "file:///etc/passwd")!, host: host) == .cancel)
        #expect(WebNavigation.decide(URL(string: "http://localhost:3107/ui/")!, host: host) == .external)
        #expect(WebNavigation.decide(URL(string: "obsidian://open?vault=JT-Vault&file=a")!, host: host) == .external)
        #expect(WebNavigation.decide(URL(string: "obsidian://new?vault=JT-Vault&file=a")!, host: host) == .cancel)
        #expect(WebNavigation.decide(URL(string: "obsidian://advanced-uri?commandid=x")!, host: host) == .cancel)
    }

    /// The « Traces » iframe loads Phoenix in place; Phoenix as the page itself, or another port, does not.
    @Test func onlyTheTracesIframeLoadsPhoenixInPlace() {
        let phoenix = URL(string: "http://127.0.0.1:6006/projects/UHJvamVjdDoy")!
        #expect(WebNavigation.decide(phoenix, host: host, mainFrame: false) == .allow)
        #expect(WebNavigation.decide(phoenix, host: host) == .external)
        #expect(WebNavigation.decide(URL(string: "http://127.0.0.1:6007/")!, host: host, mainFrame: false) == .external)
        #expect(WebNavigation.decide(URL(string: "http://localhost:6006/")!, host: host, mainFrame: false) == .external)
    }

    @Test func webUIProbeNeeds200() async {
        let recorder = RequestRecorder()
        #expect(await makeClient(status: 200, recorder: recorder).webUIAvailable())
        #expect(!(await makeClient(status: 404, recorder: recorder).webUIAvailable()))
        #expect(await recorder.requests.first?.url?.path() == "/ui/index.html")
    }
}
