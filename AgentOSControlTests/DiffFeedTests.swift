import AppKit
import Foundation
import SwiftUI
import Testing
@testable import AgentOSControl

/// The « Diffs » and « Commits » sections: the host's `git diff HEAD` snapshot and first-parent commit feed
/// (`kernel/diff_feed.py`), read like Direct is: open GETs, polled every 3 s while the section is on screen.
@Suite(.serialized) struct DiffFeedTests {
    private static let sha1 = String(repeating: "a1", count: 20)
    private static let sha2 = String(repeating: "b2", count: 20)
    private static let sha3 = String(repeating: "c3", count: 20)

    private static let reposJSON = """
    [{"id":"drift","path":"/p/quant/drift","branch":"main","dirty_files":2,"untracked":1},
     {"id":"wt1","path":"/p/wt1","branch":"wip","dirty_files":0,"untracked":0}]
    """
    private static let diffJSON = """
    {"repo":"drift","path":"/p/quant/drift","head":"\(sha3)","branch":"main","version":"v-one",
     "lines":[
      {"kind":"file","text":"f.txt","file":"f.txt"},{"kind":"hunk","text":"@@ -1,3 +1,3 @@","file":"f.txt"},
      {"kind":"ctx","text":" a","file":"f.txt"},{"kind":"del","text":"-b","file":"f.txt"},
      {"kind":"add","text":"+B","file":"f.txt"},{"kind":"meta","text":"fichier masqué","file":null},
      {"kind":"from-the-future","text":"?","file":null}],
     "truncated":true,"dirty_files":1,"untracked":0}
    """
    private static func commitJSON(_ sha: String, _ subject: String) -> String {
        """
        {"sha":"\(sha)","short":"\(sha.prefix(7))","author":"Jean","ts":"2026-10-08T14:49:02Z","subject":"\(subject)",
         "stat":[{"file":"a.swift","add":3,"del":1}],"stat_omitted":0,
         "patch_lines":[{"kind":"file","text":"a.swift","file":"a.swift"},{"kind":"add","text":"+x","file":"a.swift"}],
         "truncated":false}
        """
    }
    private static let commitsJSON = """
    {"repo":"drift","head":"\(sha3)","branch":"main","reset":false,
     "commits":[\(commitJSON(sha3, "newest")),\(commitJSON(sha2, "older"))]}
    """

    private func commit(_ sha: String, _ subject: String = "s") -> FeedCommit {
        FeedCommit(sha: sha, short: String(sha.prefix(7)), author: "Jean", ts: "2026-10-08T14:49:02Z", subject: subject,
                   stat: [], statOmitted: 0, patchLines: [], truncated: false)
    }

    private func page(_ commits: [FeedCommit], branch: String = "main", head: String? = nil,
                      reset: Bool = false) -> CommitPage {
        CommitPage(repo: "drift", head: head ?? commits.first?.sha ?? "", branch: branch, reset: reset,
                   commits: commits)
    }

    /// A host that answers each route with its body; every request is recorded.
    private func routedClient(_ recorder: RequestRecorder, routes: [String: String]) -> HostClient {
        HostClient(
            baseURL: URL(string: "http://127.0.0.1:3107")!, token: { "test-token" },
            transport: { request in
                await recorder.record(request)
                let body = routes[request.url?.path() ?? ""] ?? "{}"
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            })
    }

    // MARK: Host calls

    @Test func theRepoListDecodesFromAnArrayAndAsksNoToken() async throws {
        let recorder = RequestRecorder()
        let repos = try await makeClient(body: Self.reposJSON, recorder: recorder).diffRepos()
        #expect(repos == [
            DiffRepo(id: "drift", path: "/p/quant/drift", branch: "main", dirtyFiles: 2, untracked: 1),
            DiffRepo(id: "wt1", path: "/p/wt1", branch: "wip", dirtyFiles: 0, untracked: 0),
        ])
        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path() == "/api/diff/repos" && request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aSnapshotDecodesLinesAndTheRepoTravelsInTheQuery() async throws {
        let recorder = RequestRecorder()
        let snapshot = try await makeClient(body: Self.diffJSON, recorder: recorder).diff(repo: "drift", limit: 800)
        #expect(snapshot.version == "v-one" && snapshot.branch == "main" && snapshot.head == Self.sha3)
        #expect(snapshot.truncated && snapshot.dirtyFiles == 1 && snapshot.untracked == 0)
        #expect(snapshot.lines.map(\.kind) == ["file", "hunk", "ctx", "del", "add", "meta", "from-the-future"])
        #expect(snapshot.lines[5].file == nil && snapshot.lines[0].file == "f.txt")
        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path() == "/api/diff" && request.url?.query() == "limit=800&repo=drift")
    }

    @Test func aRepoIdIsPercentEncodedInTheQuery() async throws {
        let recorder = RequestRecorder()
        _ = try? await makeClient(body: Self.diffJSON, recorder: recorder).diff(repo: "a b&c", limit: 5)
        #expect(await recorder.requests.first?.url?.query() == "limit=5&repo=a%20b%26c")
    }

    @Test func commitsDecodeAndAfterIsOnlySentWhenThereIsOne() async throws {
        let recorder = RequestRecorder()
        let client = makeClient(body: Self.commitsJSON, recorder: recorder)
        let first = try await client.commits(repo: "drift", after: "", limit: 20)
        _ = try await client.commits(repo: "drift", after: Self.sha3, limit: 20)
        #expect(first.head == Self.sha3 && first.commits.map(\.subject) == ["newest", "older"])
        #expect(first.branch == "main" && !first.reset)
        let newest = first.commits[0]
        #expect(newest.stat == [CommitStat(file: "a.swift", add: 3, del: 1)] && newest.truncated == false)
        #expect(newest.patchLines.map(\.kind) == ["file", "add"] && newest.short == String(Self.sha3.prefix(7)))
        let queries = await recorder.requests.map { $0.url?.query() ?? "" }
        #expect(queries == ["limit=20&repo=drift", "after=\(Self.sha3)&limit=20&repo=drift"])
    }

    @Test func aCommitWithoutOptionalFieldsStillDecodes() async throws {
        let body = #"{"repo":"r","head":"","commits":[{"sha":"abcd","short":"abcd","author":"A","ts":"2026-10-08T14:49:02Z","# +
            #""subject":"s","stat":[],"patch_lines":[],"truncated":false}]}"#
        let got = try await makeClient(body: body, recorder: RequestRecorder()).commits(repo: "r", after: "", limit: 1)
        #expect(got.commits[0].statOmitted == 0)  // a host that predates the field
        #expect(got.branch == "" && !got.reset)  // nor does it know the branch or the reset
    }

    @Test func aMalformedAnswerIsADecodingErrorNotABlankScreen() async {
        let client = makeClient(body: #"{"lines":"nope"}"#, recorder: RequestRecorder())
        await #expect(throws: HostError.decoding("DiffSnapshot")) { try await client.diff(repo: "x", limit: 1) }
    }

    // MARK: Lines

    @Test func aLineIsDrawnByItsKindAndAnUnknownKindStaysQuiet() {
        func style(_ kind: String) -> DiffLine.Style { DiffLine(kind: kind, text: "t", file: nil).style }
        #expect(["file", "hunk", "add", "del", "ctx", "meta"].map(style) == [.file, .hunk, .add, .del, .ctx, .meta])
        #expect(style("from-the-future") == .meta)
    }

    // MARK: Picker

    @Test func theSavedRepoIsKeptWhileItExistsElseTheFirstOne() {
        let repos = [
            DiffRepo(id: "drift", path: "/a", branch: "main", dirtyFiles: 0, untracked: 0),
            DiffRepo(id: "wt1", path: "/b", branch: "wip", dirtyFiles: 0, untracked: 0),
        ]
        #expect(RepoChoice.resolve(saved: "wt1", in: repos) == "wt1")
        #expect(RepoChoice.resolve(saved: "gone", in: repos) == "drift")
        #expect(RepoChoice.resolve(saved: "", in: repos) == "drift")
        #expect(RepoChoice.resolve(saved: "wt1", in: []) == nil)
    }

    // MARK: Diff state

    @Test func theDiffRedrawsOnlyWhenItsVersionChanges() {
        func snapshot(_ version: String, branch: String = "main") -> DiffSnapshot {
            DiffSnapshot(repo: "drift", path: "/p", head: "h", branch: branch, version: version, lines: [],
                         truncated: false, dirtyFiles: 0, untracked: 0)
        }
        var state = DiffState()
        let first = state.apply(snapshot("v1"))
        let same = state.apply(snapshot("v1"))
        let moved = state.apply(snapshot("v2"))
        #expect(first && !same && moved)  // redrawn for the first, and when the version moves
        // The version covers the header (head, branch, counts): a switched branch brings a new version, so the
        // header is never stale, and the same version means there is nothing to draw.
        let switched = state.apply(snapshot("v3", branch: "feature"))
        #expect(switched && state.snapshot?.branch == "feature")
        let again = state.apply(snapshot("v3", branch: "feature"))
        #expect(!again && state.snapshot?.version == "v3")
    }

    // MARK: Commit feed

    @Test func theFirstLoadFillsTheListWithoutHighlightingAndSetsTheCursor() {
        var feed = CommitsFeed()
        #expect(feed.newest == nil)
        feed.apply(page([commit(Self.sha3, "newest"), commit(Self.sha2, "older")]))
        #expect(feed.commits.map(\.sha) == [Self.sha3, Self.sha2] && feed.newest == Self.sha3)
        #expect(feed.fresh.isEmpty)
    }

    @Test func aNewCommitIsPutOnTopAndHighlightedOnce() {
        var feed = CommitsFeed()
        feed.apply(page([commit(Self.sha2), commit(Self.sha1)]))
        feed.apply(page([commit(Self.sha3, "new")]))  // what `after=<sha2>` answers: only the newer ones
        #expect(feed.commits.map(\.sha) == [Self.sha3, Self.sha2, Self.sha1] && feed.newest == Self.sha3)
        #expect(feed.fresh == [Self.sha3])
        feed.apply(page([]))  // nothing new: the highlight stays until it is cleared
        feed.apply(page([commit(Self.sha3)]))  // a commit seen again (a poll that raced) is not repeated
        #expect(feed.commits.count == 3 && feed.fresh == [Self.sha3])
        feed.clearFresh()
        #expect(feed.fresh.isEmpty && feed.commits.count == 3)
    }

    @Test func anEmptyRepoThenItsFirstCommitIsHighlighted() {
        var feed = CommitsFeed()
        feed.apply(page([]))
        feed.apply(page([commit(Self.sha1)]))
        #expect(feed.fresh == [Self.sha1])
    }

    @Test func aRewrittenHistoryReplacesTheListAndHighlightsNothing() {
        var feed = CommitsFeed()
        feed.apply(page([commit(Self.sha2), commit(Self.sha1)], branch: "main"))
        // The host says the cursor is no ancestor of HEAD: the page is the newest commits, start over.
        let again = feed.apply(page([commit(Self.sha3, "after the rewrite")], branch: "main", reset: true))
        #expect(!again)  // the page itself is the restart: nothing to ask again
        #expect(feed.commits.map(\.sha) == [Self.sha3] && feed.fresh.isEmpty && feed.newest == Self.sha3)
    }

    @Test func aSwitchedBranchEmptiesTheListAndAsksForTheNewOneFromScratch() {
        var feed = CommitsFeed()
        feed.apply(page([commit(Self.sha2), commit(Self.sha1)], branch: "main"))
        // Same cursor accepted by the host (it is an ancestor of the other branch) but the branch changed.
        let reload = feed.apply(page([commit(Self.sha3, "on the other branch")], branch: "feature"))
        #expect(reload && feed.commits.isEmpty && feed.newest == nil && feed.fresh.isEmpty)
        feed.apply(page([commit(Self.sha3), commit(Self.sha2)], branch: "feature"))  // the answer to after=""
        #expect(feed.commits.map(\.sha) == [Self.sha3, Self.sha2] && feed.fresh.isEmpty && feed.branch == "feature")
    }

    @Test func theSameBranchAndAnOlderHostAreNotAReset() {
        var feed = CommitsFeed()
        feed.apply(page([commit(Self.sha1)], branch: ""))  // a host that predates `branch`
        let reload = feed.apply(page([commit(Self.sha2)], branch: ""))
        #expect(!reload && feed.commits.map(\.sha) == [Self.sha2, Self.sha1] && feed.fresh == [Self.sha2])
    }

    @Test func aFullPageThatIsNotCaughtUpAsksAgainFromItsNewest() {
        func more(count: Int, limit: Int = 50, head: String, reset: Bool = false) -> Bool {
            var feed = CommitsFeed()
            let commits = (0..<count).map { commit(String(format: "%040x", 100 + count - $0)) }
            let asked = page(commits, head: head, reset: reset)
            feed.apply(asked)
            return feed.hasMore(after: asked, limit: limit)
        }
        let behind = String(format: "%040x", 9999)
        let caughtUp = String(format: "%040x", 150)
        #expect(more(count: 50, head: behind))  // the host walks a burst oldest first: more is waiting
        #expect(!more(count: 50, head: caughtUp))  // the page ends at HEAD
        #expect(!more(count: 49, head: behind))  // not full
        #expect(!more(count: 50, head: behind, reset: true))  // a restart is whole
        #expect(!more(count: 0, head: behind))
    }

    @Test func theListKeepsItsNewest200() {
        var feed = CommitsFeed()
        let many = (0..<250).map { commit(String(format: "%040x", 1000 - $0)) }
        feed.apply(page(many))
        #expect(CommitsFeed.capacity == 200 && feed.commits.count == 200 && feed.commits.first?.sha == many[0].sha)
    }

    @Test func clickingACommitOpensItsPatchAndAgainClosesIt() {
        var feed = CommitsFeed()
        feed.toggle(Self.sha1)
        #expect(feed.expanded == [Self.sha1])
        feed.toggle(Self.sha2)
        feed.toggle(Self.sha1)
        #expect(feed.expanded == [Self.sha2])
    }

    // MARK: Screens

    @MainActor private func show(_ view: some View, model: ControlModel) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 640),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(model))
        window.orderFront(nil)
        return window
    }

    /// On screen the view lists the repos, reads the chosen one at once, then every 3 s, and stops as soon as it leaves.
    @MainActor @Test func theDiffsScreenPollsWhileShownAndStopsWhenGone() async throws {
        let recorder = RequestRecorder()
        let client = routedClient(recorder, routes: ["/api/diff/repos": Self.reposJSON, "/api/diff": Self.diffJSON])
        let model = ControlModel(client: client, presence: .deviceOwner, notifier: nil, socket: nil)
        let window = show(DiffsView(), model: model)
        defer {
            window.contentView = nil
            window.close()
        }
        for _ in 0..<80 where await recorder.requests.count < 3 { try? await Task.sleep(for: .milliseconds(100)) }
        let queries = await recorder.requests.map { "\($0.url?.path() ?? "")?\($0.url?.query() ?? "")" }
        #expect(Array(queries.prefix(3)) == ["/api/diff/repos?", "/api/diff?limit=800&repo=drift", "/api/diff?limit=800&repo=drift"])
        window.contentView = nil
        try? await Task.sleep(for: .milliseconds(300))
        let settled = await recorder.requests.count
        try? await Task.sleep(for: DiffsView.pollInterval + .milliseconds(500))
        #expect(await recorder.requests.count == settled)
    }

    private actor Answers {
        private var bodies: [String]
        init(_ bodies: [String]) { self.bodies = bodies }
        func next() -> String {
            bodies.isEmpty ? #"{"repo":"drift","head":"","branch":"main","reset":false,"commits":[]}"# : bodies.removeFirst()
        }
    }

    /// A burst of more than a page: the host answers the oldest 50 after the cursor and the app, seeing a full page
    /// that does not reach HEAD, asks again at once from its newest, instead of letting the next poll skip the rest.
    @MainActor @Test func aFullCursorPageIsFollowedAtOnceFromItsNewest() async throws {
        let burst = (0..<50).reversed().map { Self.commitJSON(String(format: "%040x", 0x1000 + $0), "burst \($0)") }
        let head = String(format: "%040x", 0x2000)
        let fullPage = #"{"repo":"drift","head":"\#(head)","branch":"main","reset":false,"commits":["#
            + burst.joined(separator: ",") + "]}"
        let answers = Answers([Self.commitsJSON, fullPage])
        let repos = Self.reposJSON
        let recorder = RequestRecorder()
        let client = HostClient(
            baseURL: URL(string: "http://127.0.0.1:3107")!, token: { "test-token" },
            transport: { request in
                await recorder.record(request)
                let body = request.url?.path() == "/api/diff/repos" ? repos : await answers.next()
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            })
        let model = ControlModel(client: client, presence: .deviceOwner, notifier: nil, socket: nil)
        let window = show(CommitsView(), model: model)
        defer {
            window.contentView = nil
            window.close()
        }
        // Under two intervals: the second ask comes with the poll at 3 s, the third at once after it.
        for _ in 0..<50 where await recorder.requests.count < 4 { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .milliseconds(500))  // room for a fifth ask, which must not come
        let queries = await recorder.requests.map { "\($0.url?.path() ?? "")?\($0.url?.query() ?? "")" }
        let newestOfPage = String(format: "%040x", 0x1000 + 49)
        #expect(queries == [
            "/api/diff/repos?", "/api/commits?limit=20&repo=drift",
            "/api/commits?after=\(Self.sha3)&limit=50&repo=drift",
            "/api/commits?after=\(newestOfPage)&limit=50&repo=drift",
        ])
    }

    /// The first ask has no `after`; the poll after it asks for what is newer than the newest commit it holds.
    @MainActor @Test func theCommitsScreenPollsFromTheNewestShaItHasSeen() async throws {
        let recorder = RequestRecorder()
        let client = routedClient(recorder, routes: ["/api/diff/repos": Self.reposJSON, "/api/commits": Self.commitsJSON])
        let model = ControlModel(client: client, presence: .deviceOwner, notifier: nil, socket: nil)
        let window = show(CommitsView(), model: model)
        defer {
            window.contentView = nil
            window.close()
        }
        for _ in 0..<80 where await recorder.requests.count < 3 { try? await Task.sleep(for: .milliseconds(100)) }
        let queries = await recorder.requests.map { "\($0.url?.path() ?? "")?\($0.url?.query() ?? "")" }
        #expect(Array(queries.prefix(3)) == [
            "/api/diff/repos?", "/api/commits?limit=20&repo=drift",
            "/api/commits?after=\(Self.sha3)&limit=50&repo=drift",  // a cursor asks for more: no gap in a burst
        ])
        window.contentView = nil
        try? await Task.sleep(for: .milliseconds(300))
        let settled = await recorder.requests.count
        try? await Task.sleep(for: CommitsView.pollInterval + .milliseconds(500))
        #expect(await recorder.requests.count == settled)
    }
}
