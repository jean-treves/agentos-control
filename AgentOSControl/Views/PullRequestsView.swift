import SwiftUI

/// « Pull requests »: Hermès' runs in `output_mode: pr` waiting for JT (local PRs, nothing pushed). The list on the
/// left, the chosen run on the right: its figures, the end of its verify, its files and the exact diff `promote`
/// would merge. The buttons go through the existing `promote` / `dismiss` commands, behind Touch ID.
struct PullRequestsView: View {
    static let pollInterval = Duration.seconds(30)

    @Environment(ControlModel.self) private var model
    @State private var selected: String?

    var body: some View {
        let prs = model.pullRequests
        Group {
            if prs.isEmpty {
                ContentUnavailableView(
                    "Aucune pull request en attente", systemImage: SidebarItem.prs.symbol,
                    description: Text("Les runs Hermès en mode pr qui attendent ta décision apparaissent ici."))
            } else {
                HSplitView {
                    List(prs, selection: $selected) { PullRequestRow(pr: $0).tag($0.id) }
                        .frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
                    if let pr = prs.first(where: { $0.id == selected }) ?? prs.first {
                        PullRequestDetail(pr: pr).id(pr.id)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .task { await pollEvery(Self.pollInterval) { await model.refreshPullRequests() } }
    }
}

private struct PullRequestRow: View {
    let pr: PullRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: pr.title).font(.headline).lineLimit(2)
            Text(verbatim: "\(pr.model.isEmpty ? "modèle ?" : pr.model) · \(PullRequestPresentation.when(pr.createdAt))")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 6) {
                VerifyPill(ok: pr.verify.ok)
                ForEach(pr.marks, id: \.self) { Text(verbatim: $0).font(.caption).foregroundStyle(.orange).lineLimit(1) }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct VerifyPill: View {
    let ok: Bool?

    var body: some View {
        Text(verbatim: PullRequestPresentation.verify(ok))
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(ok == true ? Color.green : ok == false ? Color.red : Color.gray))
    }
}

private struct PullRequestDetail: View {
    let pr: PullRequest
    @Environment(ControlModel.self) private var model
    @State private var lines: [DiffLine]?
    @State private var diffError: String?
    @State private var busy = false
    @State private var outcome: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary.padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array((lines ?? []).enumerated()), id: \.offset) { DiffLineRow(line: $0.element) }
                }
                .textSelection(.enabled)
                .padding(6)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                if lines?.isEmpty ?? true {
                    ContentUnavailableView(diffError ?? (lines == nil ? "Lecture du diff…" : "Diff vide"),
                                           systemImage: lines == nil && diffError == nil ? "arrow.triangle.2.circlepath" : "doc")
                }
            }
        }
        .task { await loadDiff() }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: pr.title).font(.title3.bold())
            Text(verbatim: "\(pr.project) · \(pr.model) · run \(pr.runId.prefix(8)) · \(PullRequestPresentation.when(pr.createdAt))")
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            HStack(spacing: 8) {
                VerifyPill(ok: pr.verify.ok)
                Text(verbatim: PullRequestPresentation.figures(pr.run)).font(.caption)
            }
            ForEach(pr.marks, id: \.self) { Text(verbatim: $0).font(.caption).foregroundStyle(.orange) }
            if !pr.verify.tail.isEmpty {
                ScrollView {
                    Text(verbatim: pr.verify.tail).font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                .frame(maxHeight: 110)
                .background(Color(nsColor: .textBackgroundColor))
            }
            if !pr.files.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(pr.files, id: \.path) { file in
                            Text(verbatim: "\(PullRequestPresentation.counts(file))  \(file.path)")
                                .font(.system(.caption, design: .monospaced))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 90)
            }
            HStack {
                Button("Promouvoir (commit)") { Task { await act("promote", commit: "oui") } }
                    .disabled(busy || !pr.canPromote)
                Button("Promouvoir sans commit") { Task { await act("promote", commit: "non") } }
                    .disabled(busy || !pr.canPromote)
                Button("Écarter", role: .destructive) { Task { await act("dismiss", commit: nil) } }
                    .disabled(busy || !pr.canDismiss)
                if !pr.canPromote {
                    Text("Vérif rouge : promotion bloquée").font(.caption).foregroundStyle(.red)
                }
                Spacer()
            }
            if let outcome { Text(verbatim: outcome).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
        }
    }

    private func loadDiff() async {
        do {
            lines = PullRequestPresentation.lines(try await model.client.pullRequestDiff(pr.runId))
        } catch {
            diffError = error.localizedDescription
        }
    }

    /// The command from a fresh catalogue: its `run` choices are the lines the host accepts, and the run may have
    /// left them since the list was read. Touch ID is `runCommand`'s, as in Commandes.
    private func act(_ name: String, commit: String?) async {
        busy = true
        defer { busy = false }
        let spec: CommandSpec?
        do { spec = try await model.client.commands().first { $0.name == name } } catch {
            outcome = error.localizedDescription
            return
        }
        guard let spec, let choice = PullRequestPresentation.choice(for: pr.runId, in: spec) else {
            outcome = "Ce run n'est plus dans la liste de « \(name) » : il a déjà été promu ou écarté."
            await model.refreshPullRequests()
            return
        }
        var params = ["run": choice]
        if let commit { params["commit"] = commit }
        guard let launch = await model.runCommand(spec, params: params) else {
            outcome = model.failureReason
            return
        }
        outcome = CommandsView.summary(launch)
        await model.refreshPullRequests()
    }
}
