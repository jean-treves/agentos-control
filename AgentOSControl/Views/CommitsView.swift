import SwiftUI

/// « Commits »: the commits that land on a repository's branch, newest first (kernel/diff_feed.py). It asks for what
/// is newer than the newest commit it holds; a click opens a commit's stat and patch.
struct CommitsView: View {
    static let pollInterval = Duration.seconds(3)
    /// The first ask: the last commits.
    static let firstPage = 20
    /// An ask with a cursor. The host answers the commits that follow it, oldest first, so a burst larger than this is
    /// walked: a full page that does not reach HEAD is followed at once by an ask from its newest commit.
    static let cursorPage = 50
    /// Asks in one poll: a burst of 500 commits is caught up in one go, the rest at the next poll (nothing is skipped).
    static let maxAsks = 10
    /// How long a new commit stays highlighted.
    static let highlight = Duration.seconds(6)

    @Environment(ControlModel.self) private var model
    @AppStorage("feedRepo") private var saved = ""
    @State private var repos: [DiffRepo] = []
    @State private var error: String?

    var body: some View {
        RepoScreen(repos: repos, saved: $saved, error: error) { repo in CommitsPane(repo: repo).id(repo) }
            .task {
                await pollEvery(DiffsView.reposInterval) {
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

private struct CommitsPane: View {
    let repo: String
    @Environment(ControlModel.self) private var model
    @State private var feed = CommitsFeed()
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(feed.commits) { commit in
                    CommitRow(commit: commit, isFresh: feed.fresh.contains(commit.sha),
                              isOpen: feed.expanded.contains(commit.sha)) { feed.toggle(commit.sha) }
                    Divider()
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay {
            if feed.commits.isEmpty {
                ContentUnavailableView(error ?? "Aucun commit", systemImage: "arrow.triangle.branch")
            }
        }
        .overlay(alignment: .bottom) {
            if let error, !feed.commits.isEmpty {
                Text(verbatim: error).font(.caption).padding(6)
                    .background(.regularMaterial, in: Capsule()).padding(8)
            }
        }
        .task { await pollEvery(CommitsView.pollInterval) { await refresh() } }
        .task(id: feed.fresh) {
            guard !feed.fresh.isEmpty else { return }
            try? await Task.sleep(for: CommitsView.highlight)
            feed.clearFresh()
        }
    }

    private func refresh() async {
        do {
            for _ in 0..<CommitsView.maxAsks {
                let after = feed.newest ?? ""
                let limit = after.isEmpty ? CommitsView.firstPage : CommitsView.cursorPage
                let page = try await model.client.commits(repo: repo, after: after, limit: limit)
                // True: the branch changed, the list was emptied and this page dropped: ask again from scratch.
                if feed.apply(page) { continue }
                if !feed.hasMore(after: page, limit: limit) { break }
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct CommitRow: View {
    let commit: FeedCommit
    let isFresh: Bool
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.caption2).foregroundStyle(.secondary)
                Text(verbatim: commit.short).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                Text(verbatim: commit.subject).lineLimit(1)
                Spacer()
                Text(verbatim: "+\(commit.added)").font(.caption.monospaced()).foregroundStyle(.green)
                Text(verbatim: "−\(commit.deleted)").font(.caption.monospaced()).foregroundStyle(.red)
                Text(verbatim: commit.author).font(.caption).foregroundStyle(.secondary)
                if let date = commit.date { Text(date, style: .relative).font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            if isOpen { detail }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(isFresh ? Color.yellow.opacity(0.25) : Color.clear)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(commit.stat, id: \.file) { row in
                HStack(spacing: 6) {
                    Text(verbatim: "+\(row.add)").foregroundStyle(.green)
                    Text(verbatim: "−\(row.del)").foregroundStyle(.red)
                    Text(verbatim: row.file)
                }
                .font(.system(.caption, design: .monospaced))
            }
            if commit.statOmitted > 0 {
                Text(verbatim: "… \(commit.statOmitted) fichier(s) de plus").font(.caption).foregroundStyle(.secondary)
            }
            Divider().padding(.vertical, 4)
            ForEach(Array(commit.patchLines.enumerated()), id: \.offset) { _, line in DiffLineRow(line: line) }
            if commit.truncated {
                Text("tronqué").font(.caption.bold()).foregroundStyle(.orange)
            }
        }
        .textSelection(.enabled)
        .padding(.leading, 20)
    }
}
