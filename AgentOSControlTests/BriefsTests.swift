import AppKit
import Foundation
import SwiftUI
import Testing
@testable import AgentOSControl

@Suite struct BriefsTests {
    let recorder = RequestRecorder()

    @Test func decodesPendingBriefs() async throws {
        let body = #"{"briefs":[{"name":"2026-09-29-dm.md","title":"DM","status":"validé","origin":"app","project":"quant/x","output_mode":"pr","agentic_mode":"accept_diffs"}]}"#
        let briefs = try await makeClient(body: body, recorder: recorder).briefs()
        #expect(briefs.first?.outputMode == "pr" && briefs.first?.isValidated == true)
    }

    @Test func savingIsAPutWithTheTokenAndTheWholeNote() async throws {
        try await makeClient(body: #"{"name":"2026-09-29-dm.md","status":"brouillon"}"#, recorder: recorder)
            .saveBrief("2026-09-29-dm.md", text: "---\nproject: x\n---\n# DM\n")
        let request = try #require(await recorder.requests.first)
        #expect(request.httpMethod == "PUT" && request.url?.path() == "/api/briefs/2026-09-29-dm.md")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
        let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? [String: String]
        #expect(body == ["text": "---\nproject: x\n---\n# DM\n"])
    }

    @MainActor @Test func validationWithoutPresenceSendsNothing() async {
        let model = ControlModel(client: makeClient(recorder: recorder),
                                 presence: HumanPresence { _ in false }, notifier: nil, socket: nil)
        #expect(await model.validateBrief("2026-09-29-dm.md") == false)
        #expect(await recorder.requests.isEmpty)
    }

    /// Review T8.5, F10a: « Valider » sends the listed version's seal, so the host seals what JT saw.
    @MainActor @Test func validationSendsTheSealOfTheListedVersion() async throws {
        let model = ControlModel(client: makeClient(body: #"{"name":"b","status":"validé","sha256":"s"}"#,
                                                    recorder: recorder),
                                 presence: HumanPresence { _ in true }, notifier: nil, socket: nil)
        #expect(await model.validateBrief("2026-09-29-dm.md", shown: "abc123"))
        let request = try #require(await recorder.requests.first)
        let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? [String: String]
        #expect(body == ["sha256": "abc123"])
    }

    @Test func editingALaunchedBriefIsRefusedWithTheReason() async {
        let client = makeClient(status: 409, body: #"{"detail":"brief lancé : modification refusée"}"#,
                                recorder: recorder)
        await #expect(throws: HostError.host(409, "brief lancé : modification refusée")) {
            try await client.saveBrief("2026-09-29-dm.md", text: "x")
        }
    }

    /// Validation fails on the host (503 with a reason): the list shows that reason, not a missing token.
    @MainActor @Test func aFailedValidationGivesTheReasonToShow() async {
        let client = makeClient(status: 503, body: #"{"detail":"faits du harnais illisibles"}"#, recorder: recorder)
        let model = ControlModel(client: client, presence: HumanPresence { _ in true }, notifier: nil, socket: nil)
        #expect(await model.validateBrief("2026-09-29-dm.md") == false)
        #expect(model.failureReason == "faits du harnais illisibles (HTTP 503).")
    }

    /// The editor shows this sentence next to the button and stays open.
    @Test func aRefusedSaveReadsAsTheHostsReason() {
        #expect(HostError.host(409, "brief lancé : modification refusée").localizedDescription
                == "brief lancé : modification refusée (HTTP 409).")
    }

    /// The Briefs section loads the briefs and the catalogue (for the `passover` command) on appearance.
    @MainActor @Test func theBriefsSectionLoadsTheCatalogueAndTheBriefs() async {
        let model = ControlModel(client: makeClient(body: #"{"commands":[],"briefs":[]}"#, recorder: recorder),
                                 presence: HumanPresence { _ in false }, notifier: nil, socket: nil)
        // Borderless and off screen, like SidebarTests: no Dock or key-window side effect.
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 600),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BriefsSectionView().environment(model))
        window.orderFront(nil)
        defer {
            window.close()
            window.contentView = nil
        }
        var paths: Set<String> = []
        for _ in 0..<50 where !paths.isSuperset(of: ["/api/commands", "/api/briefs"]) {
            try? await Task.sleep(for: .milliseconds(100))
            paths = Set(await recorder.requests.compactMap { $0.url?.path() })
        }
        #expect(paths.isSuperset(of: ["/api/commands", "/api/briefs"]))
    }

    @Test func obsidianLinkOpensTheNoteInTheVault() {
        #expect(BriefsView.obsidianURL(for: "2026-09-29-dm.md").absoluteString
                == "obsidian://open?vault=JT-Vault&file=05-Agent-OS/passover/2026-09-29-dm.md")
    }

    @Test func pendingDecodesTheOriginColumns() async throws {
        let body = #"{"pending":[{"id":"a1","ts":1,"capability":"terminal","target":"x","run_id":"r1","timeout_at":2,"action_class":"confirm","origin_engine":"hermes-cli","origin_model":"auto:smart","origin_mode":"accept_diffs","escalated_by":"arbiter","reason":"doute"}]}"#
        let approvals = try await makeClient(body: body, recorder: recorder).pendingApprovals()
        #expect(approvals.first?.originMode == "accept_diffs" && approvals.first?.escalatedBy == "arbiter")
    }

    @Test func originSaysWhoAsksAndWhyItReachedJT() {
        var approval = Approval(id: "a1", ts: 0, capability: "terminal", target: "rm -r ./build",
                                runId: "0f0e0d0c-aaaa", timeoutAt: 0)
        approval.originEngine = "hermes-cli"
        approval.originModel = "gemma4:31b-cloud"
        approval.originMode = "auto"
        approval.escalatedBy = "arbiter"
        approval.reason = "doute sur la cible"
        // Who asks on one line, why it reached JT on its own (the popover cut the reason off when they shared one).
        #expect(ApprovalOrigin.label(approval) == "gemma4:31b-cloud via Hermès · run 0f0e0d0c · Auto")
        #expect(ApprovalOrigin.why(approval) == "Remontée par l'arbitre : doute sur la cible")
        approval.actionClass = "out_of_mandate"
        approval.escalatedBy = nil
        approval.reason = "réseau"
        #expect(ApprovalOrigin.isOutOfMandate(approval))
        #expect(ApprovalOrigin.why(approval) == "Hors mandat : réseau")
        approval.reason = nil
        #expect(ApprovalOrigin.why(approval) == "Hors mandat")
        approval.actionClass = "confirm"
        #expect(ApprovalOrigin.why(approval) == nil)
        #expect(ApprovalOrigin.engines([approval, Approval(id: "b", ts: 0, capability: nil, target: nil,
                                                           runId: nil, timeoutAt: 0)]) == ["", "hermes-cli"])
    }

    /// « Supprimer » is a DELETE under the token: the host moves the note to the vault's `_corbeille`.
    @Test func deletingIsADeleteWithTheTokenAndNoBody() async throws {
        let body = #"{"name":"2026-09-29-dm.md","status":"supprimé","trash":"05-Agent-OS/passover/_corbeille/2026-09-29-dm.md"}"#
        let trash = try await makeClient(body: body, recorder: recorder).deleteBrief("2026-09-29-dm.md")
        #expect(trash == "05-Agent-OS/passover/_corbeille/2026-09-29-dm.md")
        let request = try #require(await recorder.requests.first)
        #expect(request.httpMethod == "DELETE" && request.url?.path() == "/api/briefs/2026-09-29-dm.md")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
        #expect(request.httpBody == nil)
    }

    @MainActor @Test func deletionWithoutPresenceSendsNothing() async {
        let model = ControlModel(client: makeClient(recorder: recorder),
                                 presence: HumanPresence { _ in false }, notifier: nil, socket: nil)
        #expect(await model.deleteBrief("2026-09-29-dm.md") == nil)
        #expect(await recorder.requests.isEmpty)
        #expect(model.failureReason == ControlModel.notConfirmed)
    }

    /// The Touch ID prompt names the brief that leaves the list; only then does the DELETE go out.
    @MainActor @Test func deletionAsksTouchIDNamingTheBriefThenDeletes() async throws {
        let body = #"{"name":"2026-09-29-dm.md","status":"supprimé","trash":"05-Agent-OS/passover/_corbeille/2026-09-29-dm.md"}"#
        let model = ControlModel(client: makeClient(body: body, recorder: recorder),
                                 presence: HumanPresence { $0 == "supprimer le brief « 2026-09-29-dm.md »" },
                                 notifier: nil, socket: nil)
        #expect(await model.deleteBrief("2026-09-29-dm.md") == "05-Agent-OS/passover/_corbeille/2026-09-29-dm.md")
        #expect(await recorder.requests.first?.httpMethod == "DELETE")
    }

    /// A refused deletion (409: validated or launched) shows the host's reason, not a missing token.
    @MainActor @Test func aRefusedDeletionGivesTheReasonToShow() async {
        let client = makeClient(status: 409, body: #"{"detail":"brief validé : seul un brouillon ou un brief abandonné se supprime"}"#,
                                recorder: recorder)
        let model = ControlModel(client: client, presence: HumanPresence { _ in true }, notifier: nil, socket: nil)
        #expect(await model.deleteBrief("2026-09-29-dm.md") == nil)
        #expect(model.failureReason == "brief validé : seul un brouillon ou un brief abandonné se supprime (HTTP 409).")
    }

    /// The host deletes a draft or an abandoned brief only: the row offers « Supprimer » to those alone.
    @Test func onlyADraftOrAnAbandonedBriefOffersSupprimer() async throws {
        let row = #"{"name":"%@","title":"T","status":"%@","origin":"app","project":"p","output_mode":"pr","agentic_mode":"auto"}"#
        let rows = [("a", "brouillon"), ("b", "validé"), ("c", "abandonné"), ("d", "lancé")]
            .map { String(format: row, $0.0, $0.1) }.joined(separator: ",")
        let briefs = try await makeClient(body: #"{"briefs":[\#(rows)]}"#, recorder: recorder).briefs()
        #expect(briefs.map(\.isDeletable) == [true, false, true, false])
    }
}
