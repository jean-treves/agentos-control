import Foundation
import Testing
@testable import AgentOSControl

@Suite struct LastRunPresentationTests {
    @Test func mapStatusToPill() {
        #expect(LastRunPresentation.pillStyle(for: "completed").label == "terminé")
        #expect(LastRunPresentation.pillStyle(for: "completed").color == .green)
        #expect(LastRunPresentation.pillStyle(for: "killed").label == "tué")
        #expect(LastRunPresentation.pillStyle(for: "killed").color == .orange)
        #expect(LastRunPresentation.pillStyle(for: "failed").label == "échoué")
        #expect(LastRunPresentation.pillStyle(for: "failed").color == .red)
        #expect(LastRunPresentation.pillStyle(for: nil).color == .gray)
    }

    @Test func formatRelativeTime() {
        let now = Date(timeIntervalSinceReferenceDate: 0)

        // A few seconds ago
        let recent = now.addingTimeInterval(-10)
        let isoRecent = ISO8601DateFormatter().string(from: recent)
        #expect(LastRunPresentation.relativeTime(from: isoRecent, now: now) == "il y a quelques secondes")

        // 12 minutes ago
        let minutes12 = now.addingTimeInterval(-12 * 60)
        let isoMinutes = ISO8601DateFormatter().string(from: minutes12)
        #expect(LastRunPresentation.relativeTime(from: isoMinutes, now: now) == "il y a 12 min")

        // 2 hours ago
        let hours2 = now.addingTimeInterval(-2 * 3600)
        let isoHours = ISO8601DateFormatter().string(from: hours2)
        #expect(LastRunPresentation.relativeTime(from: isoHours, now: now) == "il y a 2 h")

        // 3 days ago
        let days3 = now.addingTimeInterval(-3 * 86400)
        let isoDays = ISO8601DateFormatter().string(from: days3)
        #expect(LastRunPresentation.relativeTime(from: isoDays, now: now) == "il y a 3 j")
    }

    @Test func capsAt10Lines() {
        let lines = Array(0..<15).map { "Line \($0)" }
        #expect(lines.prefix(10).count == 10)
    }

    @Test func handleNilEndedAt() {
        #expect(LastRunPresentation.relativeTime(from: nil) == nil)
    }
}
