import Foundation

/// A column of the Direct section: the two panes of `agentos tail` (kernel/tail.py `HEADERS`).
nonisolated enum TailEngine: String, CaseIterable, Sendable {
    case claude, hermes

    var title: String {
        switch self {
        case .claude: "Claude — agents Claude Code"
        case .hermes: "Hermès — agents Hermès"
        }
    }
}

/// One line of `GET /api/tail`: what a tmux pane prints, as fields. `text` is the host's summary (secrets masked,
/// control characters flattened); `tone` is `ok`, `info`, `warn` or `error`, the red of the pane being `error`.
nonisolated struct TailLine: Decodable, Sendable, Hashable, Identifiable {
    let seq: Int
    let ts: String
    let engine: String
    /// The kernel run, 8 characters: what `agentos tail <run>` takes.
    let run: String
    let type: String
    let text: String
    let tone: String

    var id: Int { seq }

    /// How the row is drawn; the view maps it to a colour.
    enum Accent: Sendable { case green, secondary, blue, orange, red }

    var accent: Accent {
        switch tone {
        case "ok": .green
        case "warn": .orange
        case "error": .red
        // The pane prints a handoff blue; `info` is otherwise the quiet tone. An unknown tone stays readable.
        default: type == "memory.handoff" ? .blue : .secondary
        }
    }

    func clock(in timeZone: TimeZone = .current) -> String { clockString(ts, in: timeZone) }
}

/// `GET /api/tail?after_seq=&limit=`: with a cursor the lines after it, without (0) the newest ones. `lastSeq` is
/// the last event the host looked at, also when it is in no column: the next ask starts there.
nonisolated struct TailPage: Decodable, Sendable, Equatable {
    let lines: [TailLine]
    let lastSeq: Int
}

/// The Direct section's lines, one list per engine, and the cursor of the next ask. Pure: the view polls, this folds.
nonisolated struct TailFeed: Equatable, Sendable {
    /// Lines kept per engine: a busy one never pushes the other out.
    static let capacity = 300

    private(set) var lastSeq = 0
    private var columns: [TailEngine: [TailLine]] = [:]

    func lines(_ engine: TailEngine) -> [TailLine] { columns[engine] ?? [] }

    mutating func apply(_ page: TailPage) {
        let cursor = lastSeq
        for line in page.lines where line.seq > cursor {
            // An engine that is not a column (a third one, one day) is dropped, its sequence still passed.
            guard let engine = TailEngine(rawValue: line.engine) else { continue }
            columns[engine, default: []].append(line)
        }
        for (engine, lines) in columns where lines.count > Self.capacity {
            columns[engine] = Array(lines.suffix(Self.capacity))
        }
        lastSeq = max(lastSeq, page.lastSeq, page.lines.last?.seq ?? 0)
    }

    /// Whether to ask again at once, after `apply(page)` of an ask that started from cursor `before`: the page was
    /// full, so more may be waiting, and it moved the cursor (a host that keeps answering full pages without moving
    /// on is not followed forever). Never after the first ask (cursor 0): that page is the newest lines of each
    /// engine, already the end of the journal.
    func hasMore(after page: TailPage, from before: Int, limit: Int) -> Bool {
        before > 0 && page.lines.count == limit && lastSeq > before
    }
}
