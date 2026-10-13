import Foundation

/// One code edit of `GET /api/edits` (kernel/edit_feed.py): the file, the tool, and the diff lines the host built.
/// `lines` reuse `DiffLine` (kind hunk|add|del|ctx|meta); its `file` key is absent here, hence optional there.
nonisolated struct EditEvent: Decodable, Sendable, Hashable, Identifiable {
    let seq: Int
    let ts: String
    let session: String
    let project: String
    let cwd: String
    let file: String
    let tool: String
    let op: String
    let lines: [DiffLine]
    /// The host cut the diff: the view says so under it.
    let truncated: Bool
    /// The content was withheld (secrets); the lines hold a meta notice.
    let masked: Bool

    var id: Int { seq }

    func clock(in timeZone: TimeZone = .current) -> String { clockString(ts, in: timeZone) }
}

/// `GET /api/edits?after_seq=&limit=`: with a cursor the edits after it, ascending; without, the newest ones.
nonisolated struct EditsPage: Decodable, Sendable, Equatable {
    let events: [EditEvent]
    let lastSeq: Int
}

/// The Modifs section's edits and the cursor of the next ask. Pure: the view polls, this folds.
nonisolated struct EditsFeed: Equatable, Sendable {
    static let capacity = 300

    private(set) var lastSeq = 0
    private(set) var events: [EditEvent] = []

    mutating func fold(page: EditsPage) {
        // The host's ring restarted (its cursor went back): what we hold is from another life, start again from 0.
        if page.lastSeq < lastSeq {
            self = EditsFeed()
            return
        }
        let cursor = lastSeq
        events.append(contentsOf: page.events.filter { $0.seq > cursor })
        if events.count > Self.capacity { events = Array(events.suffix(Self.capacity)) }
        lastSeq = max(lastSeq, page.lastSeq, page.events.last?.seq ?? 0)
    }
}
