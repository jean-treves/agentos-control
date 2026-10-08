import SwiftUI

/// What the Pitch window does, apart from the view so that a test drives the path the window takes.
@Observable
final class PitchFlow {
    var kind = "pitch"
    var topic = ""
    var pitch = ""
    var answer = ""
    /// Between two reads of the grand jury's verdict.
    var pollInterval: Duration = .seconds(5)
    private(set) var session: PitchSession?
    private(set) var busy = false
    /// Why the last step did nothing (the host's refusal, Touch ID not confirmed, host unreachable).
    private(set) var problem: String?
    /// What JT should know that is not an error (an answer the host took after the app gave up).
    private(set) var notice: String?

    private static func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var canBegin: Bool { !busy && !Self.isBlank(topic) && !Self.isBlank(pitch) }

    var isDeliberating: Bool { session.map { $0.verdictRunId != nil && $0.verdict == nil } ?? false }

    /// The jurors wait for JT while the last turn is theirs: after the last round JT's answer ends the
    /// session (the host asks no more), so only the verdict is left.
    var awaitingAnswer: Bool {
        guard let session, session.verdictRunId == nil, session.verdict == nil else { return false }
        return session.turns.last.map { $0.speaker != "JT" } ?? false
    }

    var canAnswer: Bool { awaitingAnswer && !busy && !Self.isBlank(answer) }

    var canAskVerdict: Bool {
        guard let session else { return false }
        return session.verdictRunId == nil && session.verdict == nil && !busy
    }

    func begin(using model: ControlModel) async {
        guard canBegin else { return }
        busy = true
        defer { busy = false }
        problem = nil
        if let started = await model.startPitch(kind: kind, topic: topic, pitch: pitch) {
            session = started
        } else {
            problem = model.failureReason
        }
    }

    /// What JT typed stays in the box when the host did not take it. The app gives up at 200 s while the
    /// host's jurors may take 180 s each, so a failed send reads the session back before it lets JT send
    /// again: an answer that landed after the timeout must not become a second JT turn and one more round.
    func send(using model: ControlModel) async {
        guard canAnswer, let id = session?.id else { return }
        busy = true
        defer { busy = false }
        problem = nil
        notice = nil
        if let next = await model.answerPitch(id, text: answer) {
            session = next
            answer = ""
        } else {
            problem = model.failureReason
            await readBack(id, after: session?.turns.count ?? 0, using: model)
        }
    }

    /// The host's session after a failed send; unreadable (host still busy, down): left as it is.
    private func readBack(_ id: String, after turnCount: Int, using model: ControlModel) async {
        guard let fresh = try? await model.client.pitch(id: id) else { return }
        session = fresh
        guard fresh.turns.count > turnCount else { return }
        answer = ""
        problem = nil
        notice = "La réponse était passée malgré l'erreur : la séance est relue, rien à renvoyer."
    }

    func requestVerdict(using model: ControlModel) async {
        guard canAskVerdict, let id = session?.id else { return }
        busy = true
        defer { busy = false }
        problem = nil
        notice = nil
        if let next = await model.requestPitchVerdict(id) {
            session = next
        } else {
            problem = model.failureReason
        }
    }

    /// Reads the session until the verdict is in, or the grand jury run ended badly (the host then clears
    /// its run id and says why). A host that is down for a moment is tried again; one that forgot the
    /// session is not.
    func pollVerdict(using model: ControlModel) async {
        guard let id = session?.id else { return }
        while !Task.isCancelled, isDeliberating {
            try? await Task.sleep(for: pollInterval)
            do { session = try await model.client.pitch(id: id) } catch {
                if case .notFound = error {
                    problem = error.localizedDescription
                    return
                }
            }
        }
    }
}

/// Pitch preparator (spec §15.4): three jurors ask, JT answers, the Opus grand jury concludes.
struct PitchView: View {
    @Environment(ControlModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var flow = PitchFlow()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let session = flow.session { exchange(session) } else { setup }
            if flow.busy { ProgressView("Le jury réfléchit…") }
            if let problem = flow.problem { Text(verbatim: problem).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if let notice = flow.notice { Text(verbatim: notice).font(.caption).foregroundStyle(.secondary) }
        }
        .padding()
        .frame(minWidth: 640, minHeight: 540)
        // The grand jury takes minutes: Esc must not drop the window on a verdict about to arrive (the host
        // writes the note either way, T8.7-fix F2). « Fermer » stays JT's explicit way out.
        .interactiveDismissDisabled(flow.isDeliberating)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        .task(id: flow.session?.verdictRunId) { await flow.pollVerdict(using: model) }
    }

    private var setup: some View {
        @Bindable var flow = flow
        return Form {
            Picker("Séance", selection: $flow.kind) {
                Text("Pitch").tag("pitch")
                Text("Entretien").tag("entretien")
            }
            TextField("Sujet (idée, poste visé)", text: $flow.topic)
            TextEditor(text: $flow.pitch).frame(minHeight: 160)
            Button("Commencer (Touch ID)") { Task { await flow.begin(using: model) } }
                .disabled(!flow.canBegin)
        }
        .formStyle(.grouped)
    }

    private func exchange(_ session: PitchSession) -> some View {
        @Bindable var flow = flow
        return VStack(alignment: .leading) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(session.turns.enumerated()), id: \.offset) { _, turn in
                        VStack(alignment: .leading) {
                            Text(verbatim: turn.caption).font(.caption).foregroundStyle(turn.isDown ? .orange : .secondary)
                            Text(verbatim: turn.shown).textSelection(.enabled)
                        }
                    }
                    if let verdict = session.verdict {
                        Divider()
                        Text("Grand jury").font(.headline)
                        Text(verbatim: verdict.plainText(keepingLayout: true)).textSelection(.enabled)
                        if let note = session.note {
                            Text(verbatim: note.plainText()).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    if let failure = session.verdictError {
                        Text(verbatim: failure.plainText()).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if flow.awaitingAnswer {
                TextEditor(text: $flow.answer).frame(minHeight: 80)
            } else if flow.isDeliberating {
                ProgressView("Délibération du grand jury (Opus)…")
            }
            if session.verdict == nil && !flow.isDeliberating {
                HStack {
                    if flow.awaitingAnswer {
                        Button("Répondre") { Task { await flow.send(using: model) } }.disabled(!flow.canAnswer)
                    }
                    Spacer()
                    Button("Verdict du grand jury") { Task { await flow.requestVerdict(using: model) } }
                        .disabled(!flow.canAskVerdict)
                }
            }
        }
    }
}
