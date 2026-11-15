import Foundation

extension KeyedDecodingContainer {
    /// The value, or nil when the key is missing, null or of another type: one odd field must not blank a screen.
    nonisolated func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

/// One result of `GET /api/results?limit=` (the host's results feed): a command's run output (`kind` "run") or
/// the receipt it left (`kind` "receipt"). Every field may be missing: they default to empty, never throw.
nonisolated struct ResultEntry: Decodable, Sendable, Hashable {
    let command: String
    let title: String
    let when: String
    let status: String
    let kind: String
    let runId: String?
    let text: String

    private enum CodingKeys: String, CodingKey { case command, title, when, status, kind, runId, text }

    init(command: String = "", title: String = "", when: String = "", status: String = "", kind: String = "",
         runId: String? = nil, text: String = "") {
        self.command = command
        self.title = title
        self.when = when
        self.status = status
        self.kind = kind
        self.runId = runId
        self.text = text
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        command = container.lenient(String.self, .command) ?? ""
        title = container.lenient(String.self, .title) ?? ""
        when = container.lenient(String.self, .when) ?? ""
        status = container.lenient(String.self, .status) ?? ""
        kind = container.lenient(String.self, .kind) ?? ""
        runId = container.lenient(String.self, .runId)
        text = container.lenient(String.self, .text) ?? ""
    }

    var date: Date? { ResultsFeed.date(when) }
}

/// `GET /api/results`: newest first. A missing or odd `results` is an empty feed.
nonisolated struct ResultsPage: Decodable, Sendable, Equatable {
    let results: [ResultEntry]

    private enum CodingKeys: String, CodingKey { case results }

    init(results: [ResultEntry] = []) { self.results = results }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        results = container.lenient([ResultEntry].self, .results) ?? []
    }
}

/// How a result's `status` reads: a label, and a tone the view maps to a colour next to that label.
nonisolated struct ResultStatus: Equatable, Sendable {
    nonisolated enum Tone: Equatable, Sendable { case good, active, bad, neutral }

    let label: String
    let tone: Tone

    init(_ status: String) {
        switch status.lowercased() {
        case "completed", "ok", "success", "done": self = ResultStatus(label: "Terminé", tone: .good)
        case "running", "pending", "queued": self = ResultStatus(label: "En cours", tone: .active)
        case "failed", "error", "killed", "cancelled", "canceled", "timeout":
            self = ResultStatus(label: "Échec", tone: .bad)
        case "": self = ResultStatus(label: "Statut inconnu", tone: .neutral)
        default: self = ResultStatus(label: status, tone: .neutral)
        }
    }

    private init(label: String, tone: Tone) {
        self.label = label
        self.tone = tone
    }
}

/// The Résultats section's data: results grouped by command, each group newest first, groups by their latest
/// result. Pure: the view polls and renders, this sorts.
nonisolated struct ResultsFeed: Equatable, Sendable {
    nonisolated struct Group: Equatable, Sendable, Identifiable {
        let command: String
        /// The latest result's title, else the command key.
        let title: String
        /// Newest first.
        let results: [ResultEntry]

        var id: String { command }
        var latest: ResultEntry? { results.first }
    }

    let groups: [Group]

    init(results: [ResultEntry]) {
        // Stable newest-first: an unparseable `when` sorts last, in the host's order (it already sends newest first).
        let ordered = results.enumerated().sorted { lhs, rhs in
            switch (lhs.element.date, rhs.element.date) {
            case let (a?, b?) where a != b: return a > b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.offset < rhs.offset
            }
        }.map(\.element)
        let byCommand = Dictionary(grouping: ordered, by: \.command)
        // `ordered` is newest first, so each group's first result is its latest and `ordered` fixes the groups' order.
        var seen = Set<String>()
        groups = ordered.compactMap { result in
            guard seen.insert(result.command).inserted, let list = byCommand[result.command] else { return nil }
            let title = list.first { !$0.title.isEmpty }?.title ?? result.command
            return Group(command: result.command, title: title.isEmpty ? "Sans nom" : title, results: list)
        }
    }

    func group(command: String?) -> Group? { groups.first { $0.command == command } ?? groups.first }

    /// ISO 8601 with a `+01:00` offset or `Z`, with or without fractional seconds.
    static func date(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return (try? Date.ISO8601FormatStyle(timeZoneSeparator: .colon).parse(trimmed))
            ?? (try? Date.ISO8601FormatStyle(timeZoneSeparator: .colon, includingFractionalSeconds: true).parse(trimmed))
            ?? parseTimestamp(trimmed)
    }

    /// « il y a 5 minutes », « hier »…; the raw stamp when it does not parse, "" when empty.
    static func relative(_ when: String, now: Date = .now) -> String {
        guard let date = date(when) else { return when }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
