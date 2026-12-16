import Foundation

// Shapes of `GET /api/prs` and `GET /api/prs/{run_id}/diff` (kernel/passover.py `pending_prs` / `pr_diff`): Hermès'
// runs in `output_mode: pr` whose review waits for JT. Local PRs: nothing is pushed to GitHub.
// HostClient decodes with `.convertFromSnakeCase`: properties stay camelCase (`runId`, never `run_id`).

nonisolated struct PullRequestsEnvelope: Decodable, Sendable {
    let prs: [PullRequest]
}

/// One run waiting for « Promouvoir » or « Écarter », newest first, in the order of the promote picker.
nonisolated struct PullRequest: Decodable, Sendable, Hashable, Identifiable {
    let runId: String
    let taskId: String
    let title: String
    let project: String
    let model: String
    let createdAt: String
    /// The ⚠ marks of the promote picker (diff cut, files not shown, files run outside the sandbox).
    let marks: [String]
    let verify: Verify
    let run: Figures
    let files: [File]

    var id: String { runId }

    /// A red verify blocks the merge button only: JT can always put the run aside.
    var canPromote: Bool { verify.ok != false }
    var canDismiss: Bool { true }

    nonisolated struct Verify: Decodable, Sendable, Hashable {
        /// nil: no `verify.done` receipt for this run.
        let ok: Bool?
        let tail: String
    }

    /// From the run's `run.ended` receipt.
    nonisolated struct Figures: Decodable, Sendable, Hashable {
        let tools: Int
        let seconds: Double
        let sandboxDenials: Int
    }

    /// `git diff --numstat`: a binary file has no line counts (`-`), read as nil.
    nonisolated struct File: Decodable, Sendable, Hashable {
        let path: String
        let added: Int?
        let removed: Int?
    }
}

/// `GET /api/prs/{run_id}/diff`: exactly what `promote` merges, read-only.
nonisolated struct PullRequestDiff: Decodable, Sendable {
    let runId: String
    let diff: String
}

/// What the Pull requests section shows, kept out of the view so tests can check it.
enum PullRequestPresentation {
    static func verify(_ ok: Bool?) -> String {
        switch ok {
        case true?: "Vérif verte"
        case false?: "Vérif rouge"
        case nil: "Vérif absente"
        }
    }

    /// `dd/MM HH:mm` in local time; the raw stamp when it does not parse.
    static func when(_ stamp: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
        return date?.formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour().minute()) ?? stamp
    }

    static func figures(_ run: PullRequest.Figures) -> String {
        let total = Int(run.seconds.rounded())
        let time = total < 60 ? "\(total) s" : "\(total / 60) min \(total % 60) s"
        return "\(run.tools) appels d'outils · \(time) · \(run.sandboxDenials) refus du bac à sable"
    }

    static func counts(_ file: PullRequest.File) -> String {
        guard let added = file.added, let removed = file.removed else { return "binaire" }
        return "+\(added) −\(removed)"
    }

    /// The host takes only a line of the picker (`<run_id> · <date> · <titre><marques>`), never the bare id: the
    /// line of `spec`'s `run` choices whose first token is `runID`, nil once the run left the list.
    static func choice(for runID: String, in spec: CommandSpec) -> String? {
        spec.params.first { $0.name == "run" }?.choices?.first { $0.prefix { $0 != " " } == runID }
    }

    /// The row to highlight: the picked run while it is listed, else the first one.
    static func selection(_ selected: String?, in prs: [PullRequest]) -> String? {
        prs.contains { $0.id == selected } ? selected : prs.first?.id
    }

    /// A unified diff as `DiffLine`s, classified like kernel/diff_feed.py `_parse` so `DiffLineRow` colours it.
    static func lines(_ text: String) -> [DiffLine] {
        var inHunk = false
        var out: [DiffLine] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let kind: String
            if raw.hasPrefix("diff --git ") { kind = "file"; inHunk = false }
            else if inHunk, let marker = raw.first, let hunkKind = ["+": "add", "-": "del", " ": "ctx"][marker] { kind = hunkKind }
            else if raw.hasPrefix("@@") { kind = "hunk"; inHunk = true }
            else if raw.isEmpty { continue }
            else { kind = "meta" }
            out.append(DiffLine(kind: kind, text: raw, file: nil))
        }
        return out
    }
}
