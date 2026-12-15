import Foundation

// Shapes of the host GETs the widgets read. Compiled into the widget extension and the unit tests
// (the extension cannot import the app module). Every field a route may drop is optional.

/// Epoch seconds (runs) or ISO 8601 text (journal, tasks): the host uses both.
struct HostDate: Decodable, Sendable, Equatable {
    let date: Date

    init(_ date: Date) { self.date = date }

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let seconds = try? value.decode(Double.self) {
            date = Date(timeIntervalSince1970: seconds)
            return
        }
        let text = try value.decode(String.self)
        guard let parsed = HostDate.parse(text) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "date illisible : \(text)")
        }
        date = parsed
    }

    static func parse(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}

// MARK: AgentOS (santé + activité)

/// GET /api/activity, the Système section's gauges.
struct MacHealth: Decodable, Sendable {
    struct Verdict: Decodable, Sendable { let level: String; let label: String }
    let available: Bool
    let cpuPct: Double?
    let memPressurePct: Double?
    let diskFreeGb: Double?
    let batteryPct: Double?
    let verdict: Verdict?
}

/// GET /api/runs?limit=N
struct RunsPage: Decodable, Sendable {
    struct Run: Decodable, Sendable { let title: String?; let command: String?; let status: String; let updatedAt: HostDate? }
    let runs: [Run]
}

/// GET /api/approvals/pending (only the count and the capability are shown).
struct PendingPage: Decodable, Sendable {
    struct Approval: Decodable, Sendable { let capability: String? }
    let pending: [Approval]
}

/// GET /api/tasks: the next scheduled slot is the soonest `next_run_at` of a runnable task.
struct TasksPage: Decodable, Sendable {
    struct Task: Decodable, Sendable { let title: String; let status: String; let nextRunAt: HostDate? }
    let tasks: [Task]

    static let runnable: Set<String> = ["queued", "deferred"]

    func nextSlot(after now: Date) -> (title: String, at: Date)? {
        tasks.compactMap { task -> (String, Date)? in
            guard Self.runnable.contains(task.status), let at = task.nextRunAt?.date, at > now else { return nil }
            return (task.title, at)
        }.min { $0.1 < $1.1 }
    }
}

struct AgentOSSnapshot: Sendable {
    var health: MacHealth?
    var running: [RunsPage.Run]
    var recent: [RunsPage.Run]
    var approvals: Int
    var next: (title: String, at: Date)?

    static func frenchStatus(_ status: String) -> String {
        switch status {
        case "running": "en cours"
        case "completed": "terminé"
        case "failed": "échec"
        case "killed": "tué"
        case "cancelled": "annulé"
        case "waiting_approval": "en attente"
        default: status
        }
    }
}

// MARK: Quota Claude

/// GET /api/quota
struct Quota: Decodable, Sendable {
    struct Window: Decodable, Sendable { let usedPct: Double; let resetsAt: HostDate? }
    let fiveHour: Window?
    let sevenDay: Window?
    let source: String?
    let observedAt: HostDate?
    let stale: Bool?
}

// MARK: Annonces

/// GET /api/announcements?limit=N
struct Announcements: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let ts: HostDate?
        let level: String
        let title: String
        let detail: String?
        let section: String?
    }
    let items: [Item]
}

// MARK: Raccourcis

/// `GET :8420/api/shortcuts` (Trinagochi, written by Hammerspoon's shortcuts_tile.lua): the hotkeys
/// actually bound, then the macOS ones that are on. Extra keys (`unsure`, `generated`) are ignored.
struct ShortcutList: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let combo: String
        let label: String
    }
    let hammerspoon: [Item]
    let system: [Item]

    /// The config's own hotkeys first; one Hammerspoon left unlabelled ("?") is noise in a widget.
    var rows: [Item] { hammerspoon.filter { $0.label != "?" } + system }
}

// MARK: Graphe du jour

/// GET /api/newsletters/graphs
struct DayGraphs: Decodable, Sendable {
    struct Graph: Decodable, Sendable {
        let id: String
        let title: String?
        let source: String?
        let caption: String?
        let imageUrl: URL?
        let edition: String?
    }
    let date: String
    let featuredId: String?
    let graphs: [Graph]

    var featured: Graph? { graphs.first { $0.id == featuredId } ?? graphs.first }
}

// MARK: Apprendre

/// GET /api/learning/today (the session body, keyless, is not needed here).
struct LearningToday: Decodable, Sendable {
    struct Session: Decodable, Sendable {
        struct Answered: Decodable, Sendable { let score: Int; let correct: [Bool] }
        let title: String
        let minutes: Int?
        let answered: Answered?
    }
    let date: String
    let weekday: Bool
    let slots: [String: [String]]
    let main: Session?
    let deep: Session?

    /// One French line per slot: what JT has to do now, or what was done.
    func line(_ kind: String, now: Date, calendar: Calendar = .current) -> String {
        let slot = slots[kind] ?? []
        let window = slot.count == 2 ? "\(slot[0])–\(slot[1])" : ""
        let session = kind == "deep" ? deep : main
        if let done = session?.answered { return "Faite · \(done.score)/\(done.correct.count)" }
        if let session { return "\(window) · \(session.title)" }
        guard let start = slot.first, let at = Self.time(start, on: now, calendar: calendar) else { return "Pas encore prête" }
        return now < at ? "\(window) · en préparation" : "Non préparée"
    }

    private static func time(_ hhmm: String, on day: Date, calendar: Calendar) -> Date? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
}

enum HostJSON {
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }
}
