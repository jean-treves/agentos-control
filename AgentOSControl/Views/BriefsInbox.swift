import Foundation

/// Tracks which briefs the user has seen to show a badge on new ones.
/// A brief is considered "new" if JT hasn't seen it yet, or if its sha256 changed (text was modified).
/// Stored as `@AppStorage("briefsSeen")`: newline-separated `name@sha256` pairs.
struct BriefsInbox {
    private var seen: Set<String>

    init(seenRaw: String) {
        self.seen = Set(
            seenRaw.split(separator: "\n").map(String.init)
        )
    }

    var seenRaw: String {
        seen.sorted().joined(separator: "\n")
    }

    /// Is this brief new (unseen or changed)?
    func isNew(_ brief: BriefSummary) -> Bool {
        let key = "\(brief.name)@\(brief.sha256 ?? "")"
        return !seen.contains(key)
    }

    /// Mark a brief as seen.
    mutating func markSeen(_ brief: BriefSummary) {
        let key = "\(brief.name)@\(brief.sha256 ?? "")"
        seen.insert(key)
    }

    /// Count unseen briefs in a list.
    func unseenCount(_ briefs: [BriefSummary]) -> Int {
        briefs.filter { isNew($0) }.count
    }
}
