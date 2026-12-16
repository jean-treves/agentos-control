import Foundation
import Testing
@testable import AgentOSControl

@Suite struct PullRequestsTests {
    /// Two PRs as `GET /api/prs` serves them (contract of 2026-12-16, kernel/passover.py `pending_prs`): one green,
    /// one whose verify failed, with a binary file (`git diff --numstat` gives `-`, read as null).
    static let fixture = Data("""
    {"prs": [
      {"run_id": "e7b4c175-1111-2222-3333-444455556666", "task_id": "t_e5973b38b8", "title": "Modèles : coût réel",
       "project": "infra/AgentOS", "model": "deepseek/deepseek-v4.1-flash-1017", "created_at": "2026-12-16T14:02:00+00:00",
       "marks": [], "verify": {"ok": true, "tail": "42 passed"},
       "run": {"tools": 31, "seconds": 81.4, "sandbox_denials": 0},
       "files": [{"path": "kernel/passover.py", "added": 40, "removed": 3}]},
      {"run_id": "08d905dd-aaaa-bbbb-cccc-ddddeeeeffff", "task_id": "t_0123456789", "title": "PRs serveur",
       "project": "infra/AgentOS", "model": "minimax/minimax-m2.5", "created_at": "2026-12-16T12:00:00+00:00",
       "marks": ["⚠ diff tronqué"], "verify": {"ok": false, "tail": "FAILED test_pending_prs"},
       "run": {"tools": 57, "seconds": 302.0, "sandbox_denials": 2},
       "files": [{"path": "logo.png", "added": null, "removed": null}]}
    ]}
    """.utf8)

    /// HostClient's own strategy: a property spelled `run_id` would decode nil silently (the Modèles bug, b7219c4).
    static func decoded() throws -> [PullRequest] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PullRequestsEnvelope.self, from: fixture).prs
    }

    @Test func decodesTwoPullRequestsWithSnakeCaseConversion() throws {
        let prs = try Self.decoded()
        #expect(prs.count == 2)
        let green = prs[0]
        #expect(green.id == "e7b4c175-1111-2222-3333-444455556666" && green.taskId == "t_e5973b38b8")
        #expect(green.createdAt == "2026-12-16T14:02:00+00:00" && green.model == "deepseek/deepseek-v4.1-flash-1017")
        #expect(green.run.tools == 31 && green.run.seconds == 81.4 && green.run.sandboxDenials == 0)
        #expect(green.files == [.init(path: "kernel/passover.py", added: 40, removed: 3)])
        #expect(prs[1].run.sandboxDenials == 2 && prs[1].marks == ["⚠ diff tronqué"])
        #expect(prs[1].files[0].added == nil)
    }

    @Test func redVerifyGreysPromoteButStillAllowsDismiss() throws {
        let prs = try Self.decoded()
        #expect(PullRequestPresentation.verify(prs[0].verify.ok) == "Vérif verte")
        #expect(PullRequestPresentation.verify(prs[1].verify.ok) == "Vérif rouge")
        #expect(PullRequestPresentation.verify(nil) == "Vérif absente")
        #expect(prs[0].canPromote && !prs[1].canPromote)
        #expect(prs[0].canDismiss && prs[1].canDismiss)
    }

    @Test func runFiguresAndFileCounts() throws {
        let prs = try Self.decoded()
        #expect(PullRequestPresentation.figures(prs[0].run) == "31 appels d'outils · 1 min 21 s · 0 refus du bac à sable")
        #expect(PullRequestPresentation.figures(prs[1].run) == "57 appels d'outils · 5 min 2 s · 2 refus du bac à sable")
        #expect(PullRequestPresentation.counts(prs[0].files[0]) == "+40 −3")
        #expect(PullRequestPresentation.counts(prs[1].files[0]) == "binaire")
    }

    /// The host accepts only a listed choice (`<run_id> · <date> · <titre><marques>`): the bare id is refused
    /// (« valeur hors liste »), so the button sends the catalogue's own line for that run.
    @Test func promoteSendsTheCatalogueLineOfTheRun() {
        let choices = ["08d905dd-aaaa-bbbb-cccc-ddddeeeeffff · 16/12 13:00 · PRs serveur ⚠ diff tronqué",
                       "e7b4c175-1111-2222-3333-444455556666 · 16/12 15:02 · Modèles : coût réel"]
        let spec = CommandSpec(name: "promote", title: "Relecture : promouvoir", description: "", interactive: false,
                               params: [CommandParam(name: "run", label: "Run relu", kind: "choice", choices: choices,
                                                     defaultValue: nil, required: true)])
        #expect(PullRequestPresentation.choice(for: "e7b4c175-1111-2222-3333-444455556666", in: spec) == choices[1])
        #expect(PullRequestPresentation.choice(for: "e7b4c175", in: spec) == nil)
        #expect(PullRequestPresentation.choice(for: "gone", in: spec) == nil)
    }

    @Test func diffTextBecomesColouredLines() {
        let text = """
        diff --git a/k.py b/k.py
        index 1..2 100644
        --- a/k.py
        +++ b/k.py
        @@ -1,2 +1,2 @@
         keep
        -old
        +new
        \\ No newline at end of file
        """
        #expect(PullRequestPresentation.lines(text).map(\.style) == [.file, .meta, .meta, .meta, .hunk, .ctx, .del, .add, .meta])
        #expect(PullRequestPresentation.lines("").isEmpty)
    }

    /// No row picked (first open, or the picked run left): the first row is selected, so the highlighted row is the
    /// one the detail shows.
    @Test func selectionFallsBackToTheFirstListedRun() throws {
        let prs = try Self.decoded()
        #expect(PullRequestPresentation.selection(nil, in: prs) == prs[0].id)
        #expect(PullRequestPresentation.selection(prs[1].id, in: prs) == prs[1].id)
        #expect(PullRequestPresentation.selection("gone", in: prs) == prs[0].id)
        #expect(PullRequestPresentation.selection(nil, in: []) == nil)
    }

    /// The promotion's result (the commit it made) must outlive the refresh that drops the PR from the list: the
    /// detail that showed it disappears with the row, so the outcome lives in the model.
    @MainActor @Test func outcomeStaysReadableAfterThePullRequestLeavesTheList() async throws {
        let pr = try Self.decoded()[0]
        let choice = "\(pr.runId) · 16/12 15:02 · Modèles : coût réel"
        let catalogue = #"{"commands":[{"name":"promote","title":"Relecture : promouvoir","description":"d","interactive":false,"#
            + #""params":[{"name":"run","label":"Run relu","kind":"choice","choices":[""# + choice
            + #""],"default":null,"required":true}]}]}"#
        let routes = [
            "GET /api/commands": catalogue,
            "POST /api/commands/promote": #"{"command":"promote","task_ids":[],"run_ids":[],"result":{"commit":"abc1234"}}"#,
            "GET /api/prs": #"{"prs":[]}"#,
        ]
        let recorder = RequestRecorder()
        let client = HostClient(baseURL: URL(string: "http://127.0.0.1:3107")!, token: { "test-token" }) { request in
            await recorder.record(request)
            let body = routes["\(request.httpMethod ?? "GET") \(request.url?.path() ?? "")"] ?? "{}"
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let model = ControlModel(client: client, presence: HumanPresence { _ in true }, notifier: nil, socket: nil)
        await model.settlePullRequest(pr, command: "promote", commit: "oui")
        #expect(model.pullRequests.isEmpty)
        #expect(model.pullRequestOutcome == "promote : commit abc1234")
        let sent = await recorder.requests.first { $0.httpMethod == "POST" }
        let body = try #require(sent?.httpBody)
        #expect(try JSONDecoder().decode([String: [String: String]].self, from: body) == ["params": ["run": choice, "commit": "oui"]])
    }
}
