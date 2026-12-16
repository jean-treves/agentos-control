import Foundation
import Testing
@testable import AgentOSControl

/// « Valider tout » then « Lancer tout » (Task 9, 2026-12-16): one Touch ID for the whole batch.
@Suite struct BriefsBatchTests {
    let recorder = RequestRecorder()

    private func brief(_ name: String, _ status: String) -> BriefSummary {
        BriefSummary(name: name, title: name, status: status, origin: "app", project: "infra/x",
                     outputMode: "pr", agenticMode: "accept_diffs", sha256: "sha-\(name)")
    }

    @Test func draftsComeFirstThenValidatedThenNothing() {
        let validated = ["a", "b", "c"].map { brief("\($0).md", "validé") }
        #expect(BriefsBatch.label(for: [brief("d.md", "brouillon"), brief("e.md", "brouillon")] + validated)
                == "Valider tout (2)")
        #expect(BriefsBatch.label(for: validated) == "Lancer tout (3)")
        #expect(BriefsBatch.label(for: []) == nil)
        #expect(BriefsBatch.label(for: [brief("f.md", "abandonné")]) == nil)
    }

    @Test func theMessageCountsAndNamesEachRefusal() {
        let validated = BatchReport(kind: .validate, done: ["a.md", "b.md"],
                                    refused: [.init(name: "x.md", reason: "raison")])
        #expect(BriefsBatch.message(validated) == "2 validés, 1 refusé : x.md — raison")
        #expect(BriefsBatch.message(BatchReport(kind: .launch, done: ["a", "b", "c"], refused: [])) == "3 lancés")
        let two = BatchReport(kind: .launch, done: ["a"], refused: [.init(name: "x", reason: "r1"),
                                                                     .init(name: "y", reason: "r2")])
        #expect(BriefsBatch.message(two) == "1 lancé, 2 refusés : x — r1 ; y — r2")
        #expect(BriefsBatch.message(BatchReport(kind: .validate, done: [], refused: [], cancelled: true))
                == ControlModel.notConfirmed)
    }

    @MainActor @Test func aRefusedTouchIDSendsNothing() async {
        let model = ControlModel(client: makeClient(recorder: recorder),
                                 presence: HumanPresence { _ in false }, notifier: nil, socket: nil)
        let report = await model.validateBriefs([(name: "a.md", shown: "s1"), (name: "b.md", shown: "s2")])
        #expect(report.cancelled && report.done.isEmpty)
        let spec = CommandSpec(name: "passover", title: "Passover", description: "", interactive: false, params: [])
        #expect(await model.runCommandBatch(spec, paramsList: [["brief": "a.md"]]).cancelled)
        #expect(await recorder.requests.isEmpty)
    }

    /// One Touch ID naming the count, then one host call per brief with its listed seal, in list order.
    @MainActor @Test func oneTouchIDThenEachDraftWithItsSeal() async throws {
        let reasons = ReasonRecorder()
        let model = ControlModel(client: makeClient(body: #"{"name":"b","status":"validé","sha256":"s"}"#,
                                                    recorder: recorder),
                                 presence: HumanPresence { await reasons.add($0); return true },
                                 notifier: nil, socket: nil)
        let report = await model.validateBriefs([(name: "a.md", shown: "s1"), (name: "b.md", shown: "s2")])
        #expect(report.done == ["a.md", "b.md"] && report.refused.isEmpty)
        #expect(await reasons.values == ["valider 2 brief(s)"])
        let requests = await recorder.requests
        #expect(requests.map { $0.url?.path() } == ["/api/briefs/a.md/validate", "/api/briefs/b.md/validate"])
        let seals = try requests.map { try JSONSerialization.jsonObject(with: try #require($0.httpBody)) as? [String: String] }
        #expect(seals == [["sha256": "s1"], ["sha256": "s2"]])
    }

    /// A host refusal for one brief does not stop the others; each gets its reason.
    @MainActor @Test func aHostRefusalIsCollectedAndTheBatchGoesOn() async {
        let reasons = ReasonRecorder()
        let model = ControlModel(client: makeClient(status: 409, body: #"{"detail":"compte confiné plein"}"#,
                                                    recorder: recorder),
                                 presence: HumanPresence { await reasons.add($0); return true },
                                 notifier: nil, socket: nil)
        let spec = CommandSpec(name: "passover", title: "Passover", description: "", interactive: false, params: [])
        let report = await model.runCommandBatch(spec, paramsList: [["brief": "a.md"], ["brief": "b.md"]])
        #expect(await reasons.values == ["lancer 2 brief(s)"])
        #expect(await recorder.requests.count == 2)
        #expect(report.done.isEmpty && report.refused.map(\.name) == ["a.md", "b.md"])
        #expect(report.refused.first?.reason == "compte confiné plein (HTTP 409).")
    }
}
