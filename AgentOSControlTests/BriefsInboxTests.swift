import Testing
@testable import AgentOSControl

@Suite struct BriefsInboxTests {
    @Test func marksNewBriefsUnseenByDefault() {
        let brief1 = BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                                 outputMode: "diagnostic", agenticMode: "agentic", sha256: "abc123")
        let brief2 = BriefSummary(name: "b2", title: "T2", status: "brouillon", origin: "o", project: "p",
                                 outputMode: "diagnostic", agenticMode: "agentic", sha256: "def456")
        var inbox = BriefsInbox(seenRaw: "")
        #expect(inbox.isNew(brief1) == true)
        #expect(inbox.isNew(brief2) == true)
        #expect(inbox.unseenCount([brief1, brief2]) == 2)
    }

    @Test func tracksBriefsAsSeen() {
        let brief = BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                               outputMode: "diagnostic", agenticMode: "agentic", sha256: "abc123")
        var inbox = BriefsInbox(seenRaw: "")
        inbox.markSeen(brief)
        #expect(inbox.isNew(brief) == false)
    }

    @Test func detectsChangedBriefsBySha() {
        let brief1 = BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                                outputMode: "diagnostic", agenticMode: "agentic", sha256: "abc123")
        let brief2 = BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                                outputMode: "diagnostic", agenticMode: "agentic", sha256: "def456")
        var inbox = BriefsInbox(seenRaw: "")
        inbox.markSeen(brief1)
        #expect(inbox.isNew(brief2) == true)  // sha256 changed, so it's new again
    }

    @Test func serializesAndDeserializesSeen() {
        var inbox = BriefsInbox(seenRaw: "")
        let briefs = [
            BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                       outputMode: "diagnostic", agenticMode: "agentic", sha256: "abc123"),
            BriefSummary(name: "b2", title: "T2", status: "brouillon", origin: "o", project: "p",
                       outputMode: "diagnostic", agenticMode: "agentic", sha256: "def456"),
        ]
        for brief in briefs { inbox.markSeen(brief) }
        let raw = inbox.seenRaw
        #expect(raw.contains("b1@abc123") && raw.contains("b2@def456"))

        let restored = BriefsInbox(seenRaw: raw)
        for brief in briefs { #expect(restored.isNew(brief) == false) }
    }

    @Test func countsUnseenBriefs() {
        let briefs = [
            BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                       outputMode: "diagnostic", agenticMode: "agentic", sha256: "abc123"),
            BriefSummary(name: "b2", title: "T2", status: "brouillon", origin: "o", project: "p",
                       outputMode: "diagnostic", agenticMode: "agentic", sha256: "def456"),
            BriefSummary(name: "b3", title: "T3", status: "brouillon", origin: "o", project: "p",
                       outputMode: "diagnostic", agenticMode: "agentic", sha256: "ghi789"),
        ]
        var inbox = BriefsInbox(seenRaw: "")
        inbox.markSeen(briefs[0])
        #expect(inbox.unseenCount(briefs) == 2)
    }

    @Test func handlesNilShaAsChanged() {
        let brief1 = BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                                outputMode: "diagnostic", agenticMode: "agentic", sha256: "abc123")
        let brief2 = BriefSummary(name: "b1", title: "T1", status: "brouillon", origin: "o", project: "p",
                                outputMode: "diagnostic", agenticMode: "agentic", sha256: nil)
        var inbox = BriefsInbox(seenRaw: "")
        inbox.markSeen(brief1)
        #expect(inbox.isNew(brief2) == true)  // nil sha means changed
    }
}
