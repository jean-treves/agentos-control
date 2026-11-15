import Foundation
import Testing
@testable import AgentOSControl

/// The « Résultats » section: `GET /api/results` grouped by command, newest first.
@Suite struct ResultsTests {
    private func result(_ command: String, _ when: String, status: String = "completed", title: String = "") -> ResultEntry {
        ResultEntry(command: command, title: title, when: when, status: status, kind: "run", runId: nil, text: "t")
    }

    @Test func offsetAndZuluStampsParse() throws {
        let plus = try #require(ResultsFeed.date("2026-11-15T18:02:11+01:00"))
        let zulu = try #require(ResultsFeed.date("2026-11-15T17:02:11Z"))
        let fractional = try #require(ResultsFeed.date("2026-11-15T17:02:11.250Z"))
        #expect(plus == zulu)
        #expect(abs(fractional.timeIntervalSince(zulu) - 0.25) < 0.001)
        #expect(ResultsFeed.date("hier soir") == nil)
    }

    @Test func groupsHoldTheirResultsNewestFirstAndGroupsFollowTheirLatest() {
        let feed = ResultsFeed(results: [
            result("a", "2026-11-15T10:00:00+01:00"),
            result("b", "2026-11-15T18:00:00+01:00"),
            result("a", "2026-11-15T12:00:00+01:00"),
            result("b", "2026-11-14T09:00:00+01:00"),
        ])
        #expect(feed.groups.map(\.command) == ["b", "a"])
        #expect(feed.groups[1].results.map(\.when) == ["2026-11-15T12:00:00+01:00", "2026-11-15T10:00:00+01:00"])
        #expect(feed.groups[0].latest?.when == "2026-11-15T18:00:00+01:00")
    }

    @Test func offsetsAreComparedAsInstantsNotAsText() {
        // 18:30+02:00 is 16:30Z: older than 17:00Z although "18:30" > "17:00" as text.
        let feed = ResultsFeed(results: [result("a", "2026-11-15T18:30:00+02:00"), result("a", "2026-11-15T17:00:00Z")])
        #expect(feed.groups[0].results.map(\.when) == ["2026-11-15T17:00:00Z", "2026-11-15T18:30:00+02:00"])
    }

    @Test func anUnparseableDateSortsLastInTheHostsOrder() {
        let feed = ResultsFeed(results: [result("a", "?"), result("a", "2026-11-15T10:00:00Z"), result("a", "")])
        #expect(feed.groups[0].results.map(\.when) == ["2026-11-15T10:00:00Z", "?", ""])
    }

    @Test func titleComesFromTheResultsElseTheCommandElseAPlaceholder() {
        let feed = ResultsFeed(results: [
            result("opt", "2026-11-15T10:00:00Z", title: "Optimisation"),
            result("raw", "2026-11-15T09:00:00Z"),
            result("", "2026-11-15T08:00:00Z"),
        ])
        #expect(feed.groups.map(\.title) == ["Optimisation", "raw", "Sans nom"])
    }

    @Test func selectionFallsBackToTheFirstGroup() {
        let feed = ResultsFeed(results: [result("a", "2026-11-15T10:00:00Z"), result("b", "2026-11-15T09:00:00Z")])
        #expect(feed.group(command: "b")?.command == "b")
        #expect(feed.group(command: "gone")?.command == "a" && feed.group(command: nil)?.command == "a")
        #expect(ResultsFeed(results: []).group(command: "a") == nil)
    }

    @Test func statusesReadAsAWordAndATone() {
        #expect(ResultStatus("completed") == ResultStatus("ok"))
        #expect(ResultStatus("ok").label == "Terminé" && ResultStatus("ok").tone == .good)
        #expect(ResultStatus("running").tone == .active)
        #expect(ResultStatus("failed").label == "Échec" && ResultStatus("FAILED").tone == .bad)
        #expect(ResultStatus("").label == "Statut inconnu" && ResultStatus("").tone == .neutral)
        #expect(ResultStatus("weird").label == "weird")
    }

    @Test func relativeDateIsFrenchAndKeepsARawStampThatDoesNotParse() throws {
        let when = "2026-11-15T18:02:11+01:00"
        let now = try #require(ResultsFeed.date(when)).addingTimeInterval(5 * 60)
        #expect(ResultsFeed.relative(when, now: now) == "il y a 5 minutes")
        #expect(ResultsFeed.relative("bientôt", now: now) == "bientôt")
    }
}
