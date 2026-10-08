import Foundation

// Shapes of `GET /api/diff/repos`, `/api/diff` and `/api/commits` (kernel/diff_feed.py, docs/api/host-v1.md).
// The host redacts every line and lists secret-looking files without content; the app only draws them.

/// A repository the host can show: a registry project or a worktree.
nonisolated struct DiffRepo: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let path: String
    let branch: String
    let dirtyFiles: Int
    let untracked: Int
}

/// One line of a diff or a patch, as the host prints it (the `+` / `-` / space marker stays in `text`).
nonisolated struct DiffLine: Decodable, Sendable, Hashable {
    let kind: String
    let text: String
    let file: String?

    enum Style: Sendable { case file, hunk, add, del, ctx, meta }

    /// How the line is drawn; a kind from a newer host stays quiet.
    var style: Style {
        switch kind {
        case "file": .file
        case "hunk": .hunk
        case "add": .add
        case "del": .del
        case "ctx": .ctx
        default: .meta
        }
    }
}

/// `GET /api/diff`: a snapshot, not a stream. The files are the most recently modified first, so the first lines
/// are the freshest change; `truncated` says files or lines were cut. Redraw when `version` changes.
nonisolated struct DiffSnapshot: Decodable, Sendable, Hashable {
    let repo: String
    let path: String
    let head: String
    let branch: String
    let version: String
    let lines: [DiffLine]
    let truncated: Bool
    let dirtyFiles: Int
    let untracked: Int
}

nonisolated struct CommitStat: Decodable, Sendable, Hashable {
    let file: String
    let add: Int
    let del: Int
}

/// One commit of `GET /api/commits`, with its stat and its patch (400 lines at most).
nonisolated struct FeedCommit: Decodable, Sendable, Hashable, Identifiable {
    let sha: String
    let short: String
    let author: String
    let ts: String
    let subject: String
    let stat: [CommitStat]
    /// Files the host left out of `stat` (it lists 200).
    let statOmitted: Int
    let patchLines: [DiffLine]
    let truncated: Bool

    var id: String { sha }
    var date: Date? { parseTimestamp(ts) }
    var added: Int { stat.reduce(0) { $0 + $1.add } }
    var deleted: Int { stat.reduce(0) { $0 + $1.del } }

    init(sha: String, short: String, author: String, ts: String, subject: String, stat: [CommitStat],
         statOmitted: Int, patchLines: [DiffLine], truncated: Bool) {
        self.sha = sha
        self.short = short
        self.author = author
        self.ts = ts
        self.subject = subject
        self.stat = stat
        self.statOmitted = statOmitted
        self.patchLines = patchLines
        self.truncated = truncated
    }

    private enum CodingKeys: String, CodingKey {
        case sha, short, author, ts, subject, stat, statOmitted, patchLines, truncated
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            sha: try container.decode(String.self, forKey: .sha), short: try container.decode(String.self, forKey: .short),
            author: try container.decode(String.self, forKey: .author), ts: try container.decode(String.self, forKey: .ts),
            subject: try container.decode(String.self, forKey: .subject),
            stat: try container.decode([CommitStat].self, forKey: .stat),
            // A host that predates the field has nothing omitted to report.
            statOmitted: try container.decodeIfPresent(Int.self, forKey: .statOmitted) ?? 0,
            patchLines: try container.decode([DiffLine].self, forKey: .patchLines),
            truncated: try container.decode(Bool.self, forKey: .truncated))
    }
}

/// `GET /api/commits`. With `after` the host answers the commits that follow it, the oldest first (so a burst larger
/// than a page is walked without skipping any), newest first inside the page; `head` is HEAD, so a page whose newest
/// commit is not `head` leaves more to ask. `reset` says `after` is no ancestor of HEAD (a rewrite, another branch):
/// the page is then the newest commits and replaces the list.
nonisolated struct CommitPage: Decodable, Sendable, Hashable {
    let repo: String
    let head: String
    let branch: String
    let reset: Bool
    let commits: [FeedCommit]

    init(repo: String, head: String, branch: String = "", reset: Bool = false, commits: [FeedCommit]) {
        self.repo = repo
        self.head = head
        self.branch = branch
        self.reset = reset
        self.commits = commits
    }

    private enum CodingKeys: String, CodingKey { case repo, head, branch, reset, commits }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            repo: try container.decode(String.self, forKey: .repo), head: try container.decode(String.self, forKey: .head),
            // A host that predates them knows neither the branch nor a reset.
            branch: try container.decodeIfPresent(String.self, forKey: .branch) ?? "",
            reset: try container.decodeIfPresent(Bool.self, forKey: .reset) ?? false,
            commits: try container.decode([FeedCommit].self, forKey: .commits))
    }
}

/// Which repository a section opens on: the one chosen last time while the host still lists it, else the first.
nonisolated enum RepoChoice {
    static func resolve(saved: String, in repos: [DiffRepo]) -> String? {
        repos.contains { $0.id == saved } ? saved : repos.first?.id
    }
}

/// The snapshot on screen. A poll that brings the same `version` changes nothing, so nothing is redrawn.
nonisolated struct DiffState: Equatable, Sendable {
    private(set) var snapshot: DiffSnapshot?

    /// Whether `new` replaced the snapshot (its version differs).
    @discardableResult mutating func apply(_ new: DiffSnapshot) -> Bool {
        guard snapshot?.version != new.version else { return false }
        snapshot = new
        return true
    }
}

/// The commit list of one repository, newest first, and the cursor of the next ask (`after=<newest>`). Pure: the
/// view polls, this folds. The first load is not news; a commit that arrives later is highlighted until cleared,
/// and a restart (a rewritten history, another branch) is never news.
nonisolated struct CommitsFeed: Equatable, Sendable {
    static let capacity = 200

    private(set) var commits: [FeedCommit] = []
    private(set) var fresh: Set<String> = []
    private(set) var expanded: Set<String> = []
    /// The branch the list belongs to, `nil` before the first page; `""` for a host that does not say.
    private(set) var branch: String?
    private var loaded = false

    /// The newest commit held: what the next ask is `after`.
    var newest: String? { commits.first?.sha }

    /// Folds a page in. Returns whether the caller must ask again from scratch (`after` empty): the branch changed
    /// under the cursor, so the list was emptied and the page is dropped.
    @discardableResult mutating func apply(_ page: CommitPage) -> Bool {
        if let branch, !page.branch.isEmpty, branch != page.branch {
            self = CommitsFeed(branch: page.branch, expanded: expanded)
            return true
        }
        if page.reset {  // the host says the cursor is no ancestor of HEAD: this page is the new list
            commits = Array(page.commits.prefix(Self.capacity))
            fresh = []
        } else {
            let known = Set(commits.map(\.sha))
            // The host answers newest first and a commit it already sent (a poll that raced) is skipped by sha.
            let arrived = page.commits.filter { !known.contains($0.sha) }
            commits = Array((arrived + commits).prefix(Self.capacity))
            if loaded { fresh.formUnion(arrived.map(\.sha)) }
        }
        branch = page.branch
        loaded = true
        return false
    }

    private init(branch: String, expanded: Set<String>) {
        self.branch = branch
        self.expanded = expanded
    }

    init() {}

    /// Whether to ask again at once, after `apply(page)` of an ask for `limit` commits: the page was full and does not
    /// reach HEAD, so a burst is still waiting (a restart is whole, and a page that ends at HEAD is caught up).
    func hasMore(after page: CommitPage, limit: Int) -> Bool {
        !page.reset && page.commits.count == limit && newest != page.head
    }

    mutating func clearFresh() { fresh = [] }

    mutating func toggle(_ sha: String) {
        if !expanded.insert(sha).inserted { expanded.remove(sha) }
    }
}
