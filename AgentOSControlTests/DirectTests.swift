import AppKit
import Foundation
import SwiftUI
import Testing
@testable import AgentOSControl

/// The « Direct » section: the lines `agentos tail` prints, from `GET /api/tail`, two columns by engine.
@Suite(.serialized) struct DirectTests {
    /// Shapes of `kernel.tail.window` (invented values): a Claude run, a Hermès run, a failed tool, a handoff.
    private static let pageJSON = """
    {"lines":[
      {"seq":41,"ts":"2026-10-08T09:15:03.250Z","engine":"claude","run":"9917fcd1","type":"run.started",
       "text":"cwd ai-infra-model-drift","tone":"ok"},
      {"seq":42,"ts":"2026-10-08T09:15:04.000Z","engine":"hermes","run":"86612a18","type":"decision",
       "text":"execute_code  deny  (forbidden)","tone":"error"},
      {"seq":44,"ts":"2026-10-08T09:15:05.500Z","engine":"claude","run":"9917fcd1","type":"memory.handoff",
       "text":"ok  ai-infra-model-drift","tone":"info"}],
     "last_seq":45}
    """

    private func line(_ seq: Int, _ engine: String = "claude", tone: String = "info", type: String = "decision") -> TailLine {
        TailLine(seq: seq, ts: "2026-10-08T09:15:03Z", engine: engine, run: "9917fcd1", type: type,
                 text: "line \(seq)", tone: tone)
    }

    private func page(_ lines: [TailLine], lastSeq: Int? = nil) -> TailPage {
        TailPage(lines: lines, lastSeq: lastSeq ?? lines.last?.seq ?? 0)
    }

    // MARK: Host call

    @Test func theEnvelopeOfApiTailDecodesAndTheCursorTravels() async throws {
        let recorder = RequestRecorder()
        let got = try await makeClient(body: Self.pageJSON, recorder: recorder).tail(afterSeq: 40, limit: 500)
        #expect(got.lastSeq == 45)
        #expect(got.lines.map(\.seq) == [41, 42, 44])
        #expect(got.lines[1] == TailLine(
            seq: 42, ts: "2026-10-08T09:15:04.000Z", engine: "hermes", run: "86612a18", type: "decision",
            text: "execute_code  deny  (forbidden)", tone: "error"))
        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path() == "/api/tail" && request.url?.query() == "after_seq=40&limit=500")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)  // an open read, like the journal
    }

    @Test func aMalformedPageIsADecodingErrorNotAnEmptyScreen() async {
        let client = makeClient(body: #"{"lines":[{"seq":1}],"last_seq":1}"#, recorder: RequestRecorder())
        await #expect(throws: HostError.decoding("TailPage")) { try await client.tail(afterSeq: 0, limit: 500) }
    }

    // MARK: Feed

    @Test func theFeedSplitsByEngineAndKeepsTheHostOrder() {
        var feed = TailFeed()
        feed.apply(page([line(1), line(2, "hermes"), line(3), line(4, "hermes")]))
        #expect(feed.lines(.claude).map(\.seq) == [1, 3])
        #expect(feed.lines(.hermes).map(\.seq) == [2, 4])
        #expect(feed.lastSeq == 4)
    }

    @Test func eachEngineKeepsItsNewest300() {
        var feed = TailFeed()
        feed.apply(page((1...400).map { line($0) } + [line(401, "hermes")]))
        #expect(TailFeed.capacity == 300)
        #expect(feed.lines(.claude).count == 300 && feed.lines(.claude).first?.seq == 101 && feed.lines(.claude).last?.seq == 400)
        #expect(feed.lines(.hermes).map(\.seq) == [401])  // a busy engine never pushes the other one out
        feed.apply(page([line(402)]))
        #expect(feed.lines(.claude).count == 300 && feed.lines(.claude).first?.seq == 102)
    }

    @Test func theCursorFollowsTheHostAndAPageSeenTwiceAddsNothing() {
        var feed = TailFeed()
        let first = page([line(1), line(2)], lastSeq: 2)
        feed.apply(first)
        feed.apply(first)  // a poll answered twice, or one that raced the previous one
        #expect(feed.lines(.claude).map(\.seq) == [1, 2])
        // Events in no column (health…) move the host's cursor without a line: the next ask starts after them.
        feed.apply(page([], lastSeq: 7))
        #expect(feed.lastSeq == 7)
        feed.apply(page([line(8)], lastSeq: 8))
        feed.apply(page([], lastSeq: 3))  // never back: the host echoes the cursor it was given, at least
        #expect(feed.lastSeq == 8 && feed.lines(.claude).map(\.seq) == [1, 2, 8])
    }

    @Test func anEngineThatIsNotAColumnIsDroppedButItsSequenceIsPassed() {
        var feed = TailFeed()
        feed.apply(page([line(1, "codex"), line(2)]))
        #expect(feed.lines(.claude).map(\.seq) == [2] && feed.lines(.hermes).isEmpty && feed.lastSeq == 2)
    }

    // MARK: Lines

    @Test func aLineIsColouredByItsTone() {
        #expect(line(1, tone: "ok").accent == .green)
        #expect(line(1, tone: "info").accent == .secondary)
        #expect(line(1, tone: "info", type: "memory.handoff").accent == .blue)
        #expect(line(1, tone: "warn").accent == .orange)
        #expect(line(1, tone: "error").accent == .red)
        #expect(line(1, tone: "a-tone-from-the-future").accent == .secondary)  // an unknown tone stays readable
    }

    @Test func theClockIsHHmmssInTheGivenZoneAsTheTmuxPaneShowsIt() throws {
        let paris = try #require(TimeZone(identifier: "Europe/Paris"))
        #expect(line(1).clock(in: .gmt) == "09:15:03")
        #expect(line(1).clock(in: paris) == "11:15:03")  // UTC+2 in October, before the clocks change
        let broken = TailLine(seq: 1, ts: "2026-10-08 nope", engine: "claude", run: "-", type: "x", text: "", tone: "info")
        #expect(broken.clock(in: .gmt) == "nope")  // the raw slice, as the dialogue panes do
    }

    @Test func columnsAreHeadedAsTheTmuxPanes() {
        #expect(TailEngine.allCases.map(\.title) == ["Claude — agents Claude Code", "Hermès — agents Hermès"])
    }

    // MARK: Click

    /// Runs holds `/api/runs` ids, which are not the kernel ids the journal shows (a Hermès run is `run_…` there),
    /// so no cheap seam selects the run: the click copies the 8 characters, which `agentos tail <run>` takes.
    @MainActor @Test func aClickCopiesTheRunIdentifier() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("agentos.tests.direct.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("before", forType: .string)
        DirectView.copyRun(line(1), to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "9917fcd1")
    }

    // MARK: Screen

    /// On screen the view reads the pane's lines at once from the start, then every 3 s from its cursor, and
    /// stops as soon as it leaves.
    @MainActor @Test func theScreenPollsWhileShownFromItsCursorAndStopsWhenGone() async throws {
        let recorder = RequestRecorder()
        let model = ControlModel(
            client: makeClient(body: Self.pageJSON, recorder: recorder), presence: .deviceOwner, notifier: nil, socket: nil)
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 640),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DirectView().environment(model))
        window.orderFront(nil)
        defer {
            window.contentView = nil
            window.close()
        }
        for _ in 0..<80 where await recorder.requests.count < 2 { try? await Task.sleep(for: .milliseconds(100)) }
        let queries = await recorder.requests.map { "\($0.url?.path() ?? "")?\($0.url?.query() ?? "")" }
        #expect(Array(queries.prefix(2)) == ["/api/tail?after_seq=0&limit=500", "/api/tail?after_seq=45&limit=500"])
        window.contentView = nil
        try? await Task.sleep(for: .milliseconds(300))
        let settled = await recorder.requests.count
        // Longer than one interval: a poller that was never cancelled would ask again inside this window.
        try? await Task.sleep(for: DirectView.pollInterval + .milliseconds(500))
        #expect(await recorder.requests.count == settled)
    }

    // MARK: Catching up

    /// A host that answers, in turn, each body of the list, then empty pages (the cursor kept at 545).
    private actor Answers {
        private var bodies: [String]
        init(_ bodies: [String]) { self.bodies = bodies }
        func next() -> String { bodies.isEmpty ? #"{"lines":[],"last_seq":545}"# : bodies.removeFirst() }
    }

    /// 500 lines, seq 46...545: exactly the host's cap per ask, so more may be waiting.
    private static let fullPage: String = {
        let lines = (46...545).map {
            #"{"seq":\#($0),"ts":"2026-10-08T09:15:06Z","engine":"claude","run":"9917fcd1","type":"decision","text":"line \#($0)","tone":"info"}"#
        }
        return #"{"lines":["# + lines.joined(separator: ",") + #"],"last_seq":545}"#
    }()

    /// The first ask (cursor 0) gets the first screen; the poll after it gets a full page, and asks again at once from
    /// the end of it rather than crawl 500 lines per 3 s; the empty answer ends the catch-up until the next poll.
    @MainActor @Test func aFullPageIsFollowedAtOnceByAnAskFromItsEnd() async throws {
        let recorder = RequestRecorder()
        let answers = Answers([Self.pageJSON, Self.fullPage])
        let client = HostClient(
            baseURL: URL(string: "http://127.0.0.1:3107")!, token: { "test-token" },
            transport: { request in
                await recorder.record(request)
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(await answers.next().utf8), response)
            })
        let model = ControlModel(client: client, presence: .deviceOwner, notifier: nil, socket: nil)
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 640),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DirectView().environment(model))
        window.orderFront(nil)
        defer {
            window.contentView = nil
            window.close()
        }
        // Under two intervals: with the loop the third ask lands at about 3 s, without it at the poll after (about 6 s).
        for _ in 0..<50 where await recorder.requests.count < 3 { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .milliseconds(500))  // room for a fourth ask, which must not come
        let queries = await recorder.requests.map { "\($0.url?.path() ?? "")?\($0.url?.query() ?? "")" }
        #expect(queries == [
            "/api/tail?after_seq=0&limit=500", "/api/tail?after_seq=45&limit=500", "/api/tail?after_seq=545&limit=500",
        ])
    }

    /// Opening the section is one ask: a first ask (cursor 0) fills to the host's cap with the newest lines of each
    /// engine, it is already the end of the journal, and asking again from there would only scan it a second time.
    @MainActor @Test func openingTheSectionIsOneAskEvenWhenItsPageIsFull() async throws {
        let recorder = RequestRecorder()
        let client = makeClient(body: Self.fullPage, recorder: recorder)
        let model = ControlModel(client: client, presence: .deviceOwner, notifier: nil, socket: nil)
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 640),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DirectView().environment(model))
        window.orderFront(nil)
        defer {
            window.contentView = nil
            window.close()
        }
        for _ in 0..<50 where await recorder.requests.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(1))  // far from the 3 s of the next poll
        let queries = await recorder.requests.map { "\($0.url?.path() ?? "")?\($0.url?.query() ?? "")" }
        #expect(queries == ["/api/tail?after_seq=0&limit=500"])
    }

    /// The loop's guard, apart from the timing: only a full page that moved the cursor, and not the first ask (a first
    /// ask is the newest lines of each engine, it is already the end).
    @Test func onlyAFullPageThatMovedTheCursorAsksAgain() {
        func more(count: Int, from before: Int, lastSeq: Int) -> Bool {
            var feed = TailFeed()
            feed.apply(page([], lastSeq: before))  // the cursor the ask started from
            let asked = TailPage(lines: (0..<count).map { line(before + 1 + $0) }, lastSeq: lastSeq)
            feed.apply(asked)
            return feed.hasMore(after: asked, from: before, limit: 500)
        }
        #expect(more(count: 500, from: 45, lastSeq: 545))
        #expect(!more(count: 499, from: 45, lastSeq: 544))  // not full: nothing more is waiting
        #expect(!more(count: 500, from: 0, lastSeq: 500))  // the first ask
        // A host that keeps answering full pages of lines already seen, without moving its cursor.
        var stuck = TailFeed()
        stuck.apply(page([], lastSeq: 600))
        let again = TailPage(lines: (1...500).map { line($0) }, lastSeq: 600)
        stuck.apply(again)
        #expect(!stuck.hasMore(after: again, from: 600, limit: 500))
    }
}
