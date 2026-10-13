import Foundation
import Testing
@testable import AgentOSControl

/// The « Modifs » section: the code edits of `GET /api/edits`, folded into one capped list.
@Suite struct ModifsTests {
    private func edit(_ seq: Int) -> EditEvent {
        EditEvent(seq: seq, ts: "2026-10-12T14:03:22Z", session: "a1b2c3d4", project: "AgentOS", cwd: "/tmp",
                  file: "kernel/edit_feed.py", tool: "Edit", op: "update", lines: [], truncated: false, masked: false)
    }

    private func page(_ events: [EditEvent], lastSeq: Int? = nil) -> EditsPage {
        EditsPage(events: events, lastSeq: lastSeq ?? events.last?.seq ?? 0)
    }

    @Test func foldAppendsAndAPageSeenTwiceAddsNothing() {
        var feed = EditsFeed()
        feed.fold(page: page([edit(1), edit(2)]))
        feed.fold(page: page([edit(1), edit(2)]))
        feed.fold(page: page([edit(3)]))
        #expect(feed.events.map(\.seq) == [1, 2, 3] && feed.lastSeq == 3)
    }

    @Test func theRingResetClearsAndRestartsFromZero() {
        var feed = EditsFeed()
        feed.fold(page: page([edit(40), edit(41)]))
        feed.fold(page: page([], lastSeq: 5))  // the host restarted: its last_seq is below our cursor
        #expect(feed.events.isEmpty && feed.lastSeq == 0)
        feed.fold(page: page([edit(1), edit(2)]))
        #expect(feed.events.map(\.seq) == [1, 2])
    }

    @Test func theFeedKeepsItsNewest300() {
        var feed = EditsFeed()
        feed.fold(page: page((1...400).map(edit)))
        #expect(EditsFeed.capacity == 300)
        #expect(feed.events.count == 300 && feed.events.first?.seq == 101 && feed.events.last?.seq == 400)
    }
}
