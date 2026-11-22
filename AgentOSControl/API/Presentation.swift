import Foundation

/// What the floor and the run detail show about one run, folded from its journal events.
/// Folding is incremental (poll with `after_seq: lastSeq`) and idempotent.
nonisolated struct RunActivity: Equatable, Sendable {
    private(set) var engine: String?
    private(set) var lastTool: String?
    private(set) var toolCalls = 0
    private(set) var lastSeq = 0
    private(set) var journalEvents = 0

    /// `policy.yaml › budgets.max_tool_calls`. host-v1 does not expose the policy, so a change
    /// there must be mirrored here (ponytail: add the budget to a host route if it ever moves).
    static let defaultMaxToolCalls = 60

    func folding(_ events: [JournalEvent]) -> RunActivity {
        var next = self
        for event in events where event.seq > next.lastSeq {
            next.lastSeq = event.seq
            next.journalEvents += 1
            next.engine = next.engine ?? event.engine
            // One `tool.requested` per tool call: the count the budget tracker compares.
            if event.type == "tool.requested" {
                next.toolCalls += 1
                next.lastTool = event.data?.tool ?? next.lastTool
            }
        }
        return next
    }

    func remainingToolCalls(limit: Int) -> Int { max(0, limit - toolCalls) }

    /// The task's `budget.max_tool_calls` when the run belongs to a task that overrides it.
    static func toolCallLimit(for run: RunSummary, tasks: [AgentTask]) -> Int {
        guard let taskId = run.taskId else { return defaultMaxToolCalls }
        return tasks.first { $0.taskId == taskId }?.budget?.maxToolCalls ?? defaultMaxToolCalls
    }
}

extension RunDetail {
    /// The list row of this run, so detail screens reuse the summary helpers (`taskId`, budget).
    nonisolated var asSummary: RunSummary {
        RunSummary(runId: runId, prompt: prompt, source: source, status: status, createdAt: createdAt,
                   updatedAt: updatedAt)
    }
}

extension RunDetail {
    /// The run detail's header. It counts the run's journal events, not `events`: that stream (`run_events`)
    /// has been written by no production code since the T1.11 server split, so it is empty for every
    /// governed run (hermes-cli included) and the header used to read « 0 événements » next to a full journal.
    nonisolated func statusLine(activity: RunActivity) -> String {
        let count = activity.journalEvents
        return "\(status) · \(source ?? "?") · \(activity.engine ?? "moteur ?") · journal : \(count) événement\(count > 1 ? "s" : "")"
    }
}

extension RunDetail {
    /// Haiku's notes about a run (`haiku.note`, `haiku.summary`: 90 s at most each) are journaled after
    /// `run.ended`; the timeline keeps listening that long.
    nonisolated static let lateReceipts: TimeInterval = 120

    /// While the run runs, and for `lateReceipts` after it ended: `updatedAt` is set by `run_store.finish` at
    /// the end. An old run is read once; polling it would reread the whole journal every 2 s for nothing.
    nonisolated func keepsListening(at now: Date) -> Bool {
        guard status != "running" else { return true }
        guard let updatedAt else { return false }
        return now.timeIntervalSince1970 - Double(updatedAt) <= Self.lateReceipts
    }
}

extension JournalEvent {
    /// One readable line per receipt; empty for events that need no detail.
    nonisolated var summary: String {
        let data = data
        let parts: [String?] = switch type {
        case "decision": [data?.verdict, data?.tool ?? data?.capability, data?.decider, data?.rule]
        case "tool.requested": [data?.tool, data?.inputExcerpt]
        case "approval.waiting": [data?.capability, data?.targetExcerpt]
        case "approval.resolved":
            [data?.approved.map { $0 ? "approuvé" : "refusé" }.map { "\($0) par \(data?.decider ?? "?")" }]
        case "run.ended": [data?.status]
        case "budget.tripped": [data?.reason]
        case "arbiter.decided": [data?.decision, data?.request, data?.reason]
        case "haiku.note": [data?.trigger, data?.haikuText]
        case "haiku.summary": [data?.validated == true ? nil : "non validé", data?.haikuText]  // F11, D45
        case "brief.validated", "brief.launched": [data?.brief]
        case "brief.widened": [data?.to, data?.why]
        case "supervisor.killed", "review.skipped": [data?.reason]
        default: []
        }
        // Every part is the journal's text: the executor's own command, its words, a raw error. One line, no
        // bidi override: a new line would hide the end of a command behind the timeline's two-line limit.
        return parts.compactMap { $0?.plainText() }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension EventData {
    /// Haiku's note, or the fact that it did not answer: a failed call is journaled with an empty note.
    nonisolated var haikuText: String? {
        guard ok == false else { return note }
        return "Haiku sans réponse" + (error.map { " (\($0))" } ?? "")
    }
}

extension TaskAction {
    /// What the host can meaningfully do from each task status (kernel/tasks.py).
    nonisolated static func available(for status: String) -> [TaskAction] {
        switch status {
        case "paused": [.resume, .cancel]
        case "queued", "deferred": [.pause, .cancel]
        default: []
        }
    }

    var label: String {
        switch self {
        case .cancel: "Annuler"
        case .pause: "Pause"
        case .resume: "Reprendre"
        }
    }
}

/// The Tasks screen's sections, in display order (2026-11-22: a flat list of raw statuses read as « figé »:
/// scheduled tasks sat in `queued` with no next slot shown, and two tasks paused in September came first).
nonisolated enum TaskSection: String, CaseIterable, Sendable {
    case active, scheduled, paused, finished

    struct Group: Sendable {
        let section: TaskSection
        let tasks: [AgentTask]
    }

    var title: String {
        switch self {
        case .active: "En cours"
        case .scheduled: "Planifiées"
        case .paused: "En pause"
        case .finished: "Terminées"
        }
    }

    /// kernel/tasks.py `TASK_STATUSES`: these four end a task.
    static let terminalStatuses: Set<String> = ["done", "failed", "killed", "cancelled"]

    /// A status the app does not know yet counts as active: shown, never hidden.
    static func of(_ task: AgentTask) -> TaskSection {
        if terminalStatuses.contains(task.status) { return .finished }
        switch task.status {
        case "paused", "deferred": return .paused
        case "queued" where isRecurring(task.schedule): return .scheduled
        default: return .active
        }
    }

    /// Non-empty sections, each sorted: running first; scheduled by next slot; deferred before paused, then the
    /// most recently changed; finished most recent first.
    static func board(_ tasks: [AgentTask], showFinished: Bool) -> [Group] {
        allCases.filter { showFinished || $0 != .finished }.compactMap { section in
            let members = tasks.filter { of($0) == section }.sorted { section.precedes($0, $1) }
            return members.isEmpty ? nil : Group(section: section, tasks: members)
        }
    }

    private func precedes(_ a: AgentTask, _ b: AgentTask) -> Bool {
        let recent = (a.updated ?? .distantPast) > (b.updated ?? .distantPast)
        switch self {
        case .active:
            let rank = { (t: AgentTask) in ["running", "waiting_approval"].contains(t.status) ? 0 : 1 }
            return rank(a) != rank(b) ? rank(a) < rank(b) : recent
        case .scheduled:
            return (a.nextRun ?? .distantFuture) < (b.nextRun ?? .distantFuture)
        case .paused:
            return a.status != b.status ? a.status == "deferred" : recent
        case .finished:
            return recent
        }
    }

    private static func isRecurring(_ schedule: String?) -> Bool { schedule.map { $0 != "once" } ?? false }

    /// What the task is doing and when, in French; the times in `timeZone`.
    static func statusLine(_ task: AgentTask, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let day = { (date: Date?) in date.map { dayMonth($0, timeZone) } }
        switch task.status {
        case "running":
            return "En cours depuis " + elapsed(from: task.updated, to: now)
        case "waiting_approval":
            return "Attend une approbation"
        case "queued" where isRecurring(task.schedule):
            let next = task.nextRun.map { "prochaine : " + slot($0, now: now, timeZone) }
            return (["Planifiée", task.schedule.map(scheduleText)] + [next]).compactMap { $0 }.joined(separator: " · ")
        case "queued":
            return "En file d'attente"
        case "deferred":
            return day(task.nextRun).map { "Reportée au \($0)" } ?? "Reportée"
        case "paused":
            let reason = task.pausedReason.map { $0 == "empty_runs" ? "runs vides" : $0 }
            let head = reason.map { "En pause : \($0)" } ?? "En pause"
            return day(task.updated).map { "\(head) · depuis le \($0)" } ?? head
        default:
            guard let word = finishedWords[task.status] else { return task.status }
            return day(task.updated).map { "\(word) le \($0)" } ?? word
        }
    }

    private static let finishedWords = ["done": "Terminée", "failed": "Échouée", "killed": "Arrêtée",
                                        "cancelled": "Annulée"]
    private static let weekdayNames = ["mon": "lundi", "tue": "mardi", "wed": "mercredi", "thu": "jeudi",
                                       "fri": "vendredi", "sat": "samedi", "sun": "dimanche"]

    /// kernel/tasks.py schedules: `daily@HH:MM`, `weekdays@HH:MM`, `<day>@HH:MM`, `every:<N>h`; else as is.
    static func scheduleText(_ schedule: String) -> String {
        let parts = schedule.split(separator: "@", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            switch parts[0] {
            case "daily": return "tous les jours à \(parts[1])"
            case "weekdays": return "en semaine à \(parts[1])"
            default: if let day = weekdayNames[parts[0]] { return "le \(day) à \(parts[1])" }
            }
        }
        if schedule.hasPrefix("every:"), schedule.hasSuffix("h"), let hours = Int(schedule.dropFirst(6).dropLast()) {
            return hours == 1 ? "toutes les heures" : "toutes les \(hours) h"
        }
        return schedule
    }

    private static func elapsed(from start: Date?, to now: Date) -> String {
        guard let start else { return "un moment" }
        let minutes = max(0, Int(now.timeIntervalSince(start)) / 60)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h " + String(format: "%02d", minutes % 60)
    }

    /// « aujourd'hui 19:00 », « demain 08:00 », « mer. 15:15 » within a week, else « 1 déc. 08:00 ».
    private static func slot(_ date: Date, now: Date, _ timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        let time = format("HH:mm", date, timeZone)
        switch days {
        case 0: return "aujourd'hui \(time)"
        case 1: return "demain \(time)"
        case 2..<7: return "\(format("EEE", date, timeZone)) \(time)"
        default: return "\(dayMonth(date, timeZone)) \(time)"
        }
    }

    private static func dayMonth(_ date: Date, _ timeZone: TimeZone) -> String { format("d MMM", date, timeZone) }

    private static func format(_ pattern: String, _ date: Date, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

extension NewTask {
    /// `TaskIn` requires both; whitespace-only would create an empty agent run.
    nonisolated var isSubmittable: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
