import Foundation
import Testing
@testable import AgentOSControl

/// The host as the Pitch window meets it: a session that starts, answers, asks for the verdict and is polled.
/// `reads`: the answers of the 1st, 2nd… `GET` of the session (the last one repeats).
nonisolated private struct PitchHost {
    static func turn(_ speaker: String, _ model: String, served: String?, text: String, down: Bool = false) -> String {
        let served = served.map { "\"\($0)\"" } ?? "null"
        return #"{"speaker":"\#(speaker)","model":"\#(model)","served":\#(served),"down":\#(down),"text":"\#(text)"}"#
    }

    static func session(
        turns: [String], round: Int, runID: String? = nil, verdict: String? = nil, error: String? = nil
    ) -> String {
        func quoted(_ value: String?) -> String { value.map { "\"\($0)\"" } ?? "null" }
        return #"{"id":"p_0123456789","kind":"pitch","topic":"AgentOS","pitch":"Un OS.","turns":[\#(turns.joined(separator: ","))],"round":\#(round),"verdict_run_id":\#(quoted(runID)),"verdict":\#(quoted(verdict)),"note":null,"verdict_error":\#(quoted(error))}"#
    }

    static let questions = [
        turn("Investisseuse", "auto:smart", served: nil, text: "Quel marché ?"),
        turn("Expert technique", "auto:smart", served: nil, text: "Quelle architecture ?"),
        turn("Analyste marché", "gemma4:31b-cloud", served: "gemma4:31b-cloud", text: "Quels concurrents ?"),
    ]
    static let first = session(turns: questions, round: 1)
    static let answered = session(turns: questions + [turn("JT", "", served: nil, text: "Le mien.")], round: 3)
    static let deliberating = session(turns: questions, round: 3, runID: "r-1")

    let recorder = RequestRecorder()
    let prompts = ReasonRecorder()
    let reads = CallCounter()

    @MainActor func model(
        present: Bool = true, start: (Int, String) = (200, PitchHost.first),
        answer: (Int, String) = (200, PitchHost.answered), answerTimesOut: Bool = false,
        verdict: (Int, String) = (200, PitchHost.deliberating),
        reads readAnswers: [(Int, String)] = [(200, PitchHost.first)]
    ) -> ControlModel {
        let (recorder, prompts, reads) = (recorder, prompts, reads)
        let client = HostClient(
            baseURL: URL(string: "http://127.0.0.1:3107")!,
            token: { "test-token" },
            transport: { request in
                await recorder.record(request)
                var (status, body) = (404, "{}")
                switch (request.httpMethod ?? "", request.url?.path() ?? "") {
                case ("POST", "/api/pitch/sessions"): (status, body) = start
                case ("POST", "/api/pitch/sessions/p_0123456789/answer"):
                    if answerTimesOut { throw URLError(.timedOut) }  // the host may have gone on all the same
                    (status, body) = answer
                case ("POST", "/api/pitch/sessions/p_0123456789/verdict"): (status, body) = verdict
                case ("GET", "/api/pitch/sessions/p_0123456789"):
                    (status, body) = readAnswers[min(await reads.next(), readAnswers.count - 1)]
                default: break
                }
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            })
        return ControlModel(
            client: client,
            presence: HumanPresence { reason in await prompts.add(reason); return present },
            notifier: nil, socket: nil)
    }

    nonisolated func paths() async -> [String] {
        await recorder.requests.map { "\($0.httpMethod ?? "") \($0.url?.path() ?? "")" }
    }
}

@MainActor @Suite struct PitchTests {
    private func begun(_ host: PitchHost, _ model: ControlModel) async -> PitchFlow {
        let flow = PitchFlow()
        flow.pollInterval = .milliseconds(1)
        flow.topic = "AgentOS"
        flow.pitch = "Un OS."
        await flow.begin(using: model)
        return flow
    }

    @Test func aSessionStartsWithOneTouchIDAndTheAnswersFollowWithoutIt() async throws {
        let host = PitchHost()
        let flow = await begun(host, host.model())
        #expect(flow.session?.turns.count == 3 && flow.problem == nil)
        #expect(await host.prompts.values == ["lancer une séance de pitch"])
        flow.answer = "Le mien."
        await flow.send(using: host.model())
        #expect(await host.prompts.values.count == 1)  // the second model is a fresh one: still one prompt each
        #expect(flow.session?.turns.last?.speaker == "JT" && flow.answer.isEmpty)
    }

    @Test func theTouchIDPromptNamesAnInterview() async {
        let host = PitchHost()
        let flow = PitchFlow()
        flow.kind = "entretien"
        flow.topic = "Quant junior"
        flow.pitch = "Mon parcours."
        await flow.begin(using: host.model(present: false))
        #expect(await host.prompts.values == ["lancer une séance d'entretien"])
    }

    @Test func withoutTouchIDNothingLeavesTheApp() async {
        let host = PitchHost()
        let flow = await begun(host, host.model(present: false))
        #expect(await host.recorder.requests.isEmpty && flow.session == nil)
        #expect(flow.problem == ControlModel.notConfirmed)
    }

    @Test func aRefusedStartShowsTheHostsReason() async {
        let host = PitchHost()
        let flow = await begun(host, host.model(start: (400, #"{"detail":"type de séance inconnu : 'x'"}"#)))
        #expect(flow.session == nil && flow.problem == "Refusé par le host : type de séance inconnu : 'x'")
    }

    @Test func theAnswerBoxIsOpenOnlyWhileTheJurorsWaitForAnAnswer() async {
        let host = PitchHost()
        let flow = await begun(host, host.model())
        flow.answer = "  "
        #expect(flow.awaitingAnswer && !flow.canAnswer)  // a blank answer is not sent
        flow.answer = "Le mien."
        #expect(flow.canAnswer && flow.canAskVerdict)
        await flow.send(using: host.model())
        // The third answer closes the rounds (last turn is JT's): only the verdict is left to ask.
        #expect(!flow.awaitingAnswer && !flow.canAnswer && flow.canAskVerdict)
    }

    @Test func aFailedAnswerKeepsWhatJTTypedAndSaysTheHostMayHaveActed() async {
        let host = PitchHost()
        let flow = await begun(host, host.model())
        flow.answer = "Le mien."
        let dead = HostClient(baseURL: URL(string: "http://127.0.0.1:3107")!, token: { "t" },
                              transport: { _ in throw URLError(.timedOut) })
        await flow.send(using: ControlModel(client: dead, presence: HumanPresence { _ in true }, notifier: nil, socket: nil))
        #expect(flow.answer == "Le mien." && flow.session?.turns.count == 3)
        #expect(flow.problem?.contains("Le host a peut-être agi") == true)
    }

    /// Review F6: the app gives up at 200 s, the host's three jurors may take 180 s each: the answer can
    /// land after the timeout, and sending it again would add a second JT turn and one more round.
    @Test func anAnswerTheHostTookAfterTheTimeoutIsReadBackNotResent() async {
        let host = PitchHost()
        let model = host.model(answerTimesOut: true, reads: [(200, PitchHost.answered)])
        let flow = await begun(host, model)
        flow.answer = "Le mien."
        await flow.send(using: model)
        #expect(flow.session?.turns.last?.speaker == "JT" && flow.answer.isEmpty && !flow.canAnswer)
        #expect(flow.problem == nil && flow.notice?.contains("rien à renvoyer") == true)
        let paths = await host.paths()
        #expect(paths.filter { $0.hasSuffix("/answer") }.count == 1)  // one attempt, none after the read-back
        #expect(paths.last == "GET /api/pitch/sessions/p_0123456789")
    }

    @Test func anAnswerTheHostDidNotTakeStaysInTheBoxToBeSentAgain() async {
        let host = PitchHost()
        let model = host.model(answerTimesOut: true, reads: [(200, PitchHost.first)])  // read back: unchanged
        let flow = await begun(host, model)
        flow.answer = "Le mien."
        await flow.send(using: model)
        #expect(flow.answer == "Le mien." && flow.canAnswer && flow.notice == nil)
        #expect(flow.session?.turns.count == 3)
        #expect(flow.problem?.contains("Le host a peut-être agi") == true)
    }

    @Test func theVerdictIsPolledUntilTheNoteIsThere() async throws {
        let host = PitchHost()
        let done = PitchHost.session(turns: PitchHost.questions, round: 3, runID: "r-1", verdict: "Points forts : le cadrage.")
        let model = host.model(reads: [(200, PitchHost.deliberating), (200, PitchHost.deliberating), (200, done)])
        let flow = await begun(host, model)
        await flow.requestVerdict(using: model)
        #expect(flow.isDeliberating && !flow.canAskVerdict && !flow.awaitingAnswer)
        await flow.pollVerdict(using: model)
        #expect(flow.session?.verdict == "Points forts : le cadrage." && !flow.isDeliberating)
        let gets = await host.paths().filter { $0.hasPrefix("GET") }
        #expect(gets.count == 3)  // stopped as soon as the verdict came
    }

    @Test func aGrandJuryThatFailedStopsTheWaitAndCanBeAskedAgain() async {
        let host = PitchHost()
        let failed = PitchHost.session(turns: PitchHost.questions, round: 3, error: "le grand jury n'a pas abouti (rate_limited) quota")
        let model = host.model(reads: [(200, PitchHost.deliberating), (200, failed)])
        let flow = await begun(host, model)
        await flow.requestVerdict(using: model)
        await flow.pollVerdict(using: model)
        #expect(!flow.isDeliberating && flow.canAskVerdict)
        #expect(flow.session?.verdictError?.contains("rate_limited") == true)
    }

    @Test func aSessionTheHostForgotStopsThePoll() async {
        let host = PitchHost()
        let model = host.model(reads: [(404, "{}")])
        let flow = await begun(host, model)
        await flow.requestVerdict(using: model)
        await flow.pollVerdict(using: model)
        #expect(flow.problem == HostError.notFound.localizedDescription)
        #expect(await host.paths().filter { $0.hasPrefix("GET") }.count == 1)
    }

    @Test func aTurnNamesTheModelAskedAndTheModelServedAndNeverGuessesOne() {
        func caption(_ speaker: String, _ model: String, _ served: String?, down: Bool = false) -> String {
            PitchTurn(speaker: speaker, model: model, served: served, down: down, text: "t").caption
        }
        #expect(caption("Analyste marché", "gemma4:31b-cloud", "gemma4:31b-cloud") == "Analyste marché · gemma4:31b-cloud")
        #expect(caption("Investisseuse", "auto:smart", nil) == "Investisseuse · demandé auto:smart · servi : inconnu")
        #expect(caption("Investisseuse", "auto:smart", "gemini-3.5-flash-lite")
                == "Investisseuse · demandé auto:smart · servi gemini-3.5-flash-lite")
        #expect(caption("Expert technique", "auto:smart", nil, down: true) == "Expert technique · auto:smart · indisponible")
        #expect(caption("JT", "", nil) == "JT")
    }

    @Test func textFromTheModelsIsShownWithoutControlOrBidiCharacters() {
        let turn = PitchTurn(speaker: "Juré", model: "m", served: nil, down: false, text: "a\u{202E}b\u{0007}c\nd")
        #expect(turn.shown == "a b c\nd")
    }
}
