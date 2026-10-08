import SwiftUI

/// « Diffs »: what the agents are changing in a repository right now, `git diff HEAD` plus the untracked files, drawn
/// as a terminal (kernel/diff_feed.py). A snapshot, not a stream: the host orders the files by modification time,
/// the freshest first, and the screen redraws only when the snapshot's `version` changes.
struct DiffsView: View {
    static let pollInterval = Duration.seconds(3)
    /// Lines asked per snapshot (the host allows 2 000).
    static let pageSize = 800
    /// The repository list is read now and then: branches and dirty counts move slowly.
    static let reposInterval = Duration.seconds(30)

    @Environment(ControlModel.self) private var model
    @AppStorage("feedRepo") private var saved = ""
    @State private var repos: [DiffRepo] = []
    @State private var error: String?

    var body: some View {
        RepoScreen(repos: repos, saved: $saved, error: error) { repo in DiffPane(repo: repo).id(repo) }
            .task {
                await pollEvery(Self.reposInterval) {
                    do {
                        repos = try await model.client.diffRepos()
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
    }
}

/// The picker of the repositories above a pane, shared by Diffs and Commits; the choice is remembered.
struct RepoScreen<Pane: View>: View {
    let repos: [DiffRepo]
    @Binding var saved: String
    let error: String?
    @ViewBuilder let pane: (String) -> Pane

    private var current: String? { RepoChoice.resolve(saved: saved, in: repos) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Dépôt", selection: Binding(get: { current ?? "" }, set: { saved = $0 })) {
                ForEach(repos) { repo in
                    Text(verbatim: Self.label(repo)).tag(repo.id)
                }
            }
            .pickerStyle(.menu).labelsHidden().frame(maxWidth: 420, alignment: .leading)
            .padding(6).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            if let current {
                pane(current)
            } else {
                ContentUnavailableView(error ?? "Aucun dépôt", systemImage: "externaldrive.badge.questionmark")
            }
        }
    }

    static func label(_ repo: DiffRepo) -> String {
        let changed = repo.dirtyFiles + repo.untracked
        return changed == 0 ? "\(repo.id) · \(repo.branch)" : "\(repo.id) · \(repo.branch) · \(changed) à committer"
    }
}

private struct DiffPane: View {
    let repo: String
    @Environment(ControlModel.self) private var model
    @State private var state = DiffState()
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let snapshot = state.snapshot {
                header(snapshot)
                Divider()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array((state.snapshot?.lines ?? []).enumerated()), id: \.offset) { _, line in
                        DiffLineRow(line: line)
                    }
                }
                .textSelection(.enabled)
                .padding(6)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                if state.snapshot?.lines.isEmpty ?? true {
                    ContentUnavailableView(
                        error ?? (state.snapshot == nil ? "Lecture…" : "Rien à committer"),
                        systemImage: state.snapshot == nil ? "arrow.triangle.2.circlepath" : "checkmark.circle")
                }
            }
        }
        .task { await pollEvery(DiffsView.pollInterval) { await refresh() } }
    }

    private func header(_ snapshot: DiffSnapshot) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: snapshot.branch).font(.headline)
            Text(verbatim: String(snapshot.head.prefix(7))).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            Text(verbatim: "\(snapshot.dirtyFiles) modifié(s) · \(snapshot.untracked) non suivi(s)")
                .font(.caption).foregroundStyle(.secondary)
            if snapshot.truncated {
                Text("tronqué").font(.caption.bold()).foregroundStyle(.orange)
            }
            Spacer()
            if let error { Text(verbatim: error).font(.caption).foregroundStyle(.red).lineLimit(1) }
        }
        .padding(6)
    }

    private func refresh() async {
        do {
            let snapshot = try await model.client.diff(repo: repo, limit: DiffsView.pageSize)
            // Assigned only when the version moved: a poll that finds the same diff redraws nothing.
            var next = state
            if next.apply(snapshot) { state = next }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One line of a diff, drawn by its kind. Plain `Text(verbatim:)`: a line is whatever the files contain, never
/// Markdown or a link.
struct DiffLineRow: View {
    let line: DiffLine

    var body: some View {
        Text(verbatim: line.text.isEmpty ? " " : line.text)
            .font(.system(.caption, design: .monospaced).weight(line.style == .file ? .bold : .regular))
            .italic(line.style == .meta)
            .foregroundStyle(line.style.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, line.style == .file ? 8 : 0)
    }
}

extension DiffLine.Style {
    var color: Color {
        switch self {
        case .add: .green
        case .del: .red
        case .file, .ctx: .primary
        case .hunk, .meta: .secondary
        }
    }
}
