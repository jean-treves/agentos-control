import Foundation

/// Gallery previews and placeholders: invented values in the host's shapes.
enum Samples {
    static let agentOS = AgentOSSnapshot(
        health: MacHealth(available: true, cpuPct: 34, memPressurePct: 52, diskFreeGb: 61, batteryPct: 80,
                          verdict: .init(level: "good", label: "Satisfaisant")),
        running: [.init(title: "Courrier : fraîcheur", command: "courrier", status: "running", updatedAt: nil)],
        recent: [.init(title: "Optimisation du Mac", command: "optimisation", status: "completed", updatedAt: nil)],
        approvals: 0, next: (title: "Newsletters : recap de 19:00", at: .now.addingTimeInterval(3600)))

    static let quota = Quota(fiveHour: .init(usedPct: 42, resetsAt: HostDate(.now.addingTimeInterval(7200))),
                             sevenDay: .init(usedPct: 18, resetsAt: HostDate(.now.addingTimeInterval(4 * 86400))),
                             source: "statusline", observedAt: HostDate(.now), stale: false)

    static let announcements = Announcements(items: [
        .init(ts: HostDate(.now), level: "ok", title: "Leçon du jour prête", detail: "Kelly · 4 questions", section: "apprendre"),
        .init(ts: HostDate(.now), level: "info", title: "Nouvelle édition du journal (midi)",
              detail: "7 newsletters · Semianalysis", section: "journal"),
        .init(ts: HostDate(.now), level: "error", title: "Run en échec : job", detail: "TypeError", section: "runs"),
    ])

    static let graph = GraphOfDay(graph: .init(id: "midi-1", title: "Capex IA des hyperscalers", source: "Semianalysis",
                                               caption: "Dépenses d'investissement trimestrielles", imageUrl: nil, edition: "midi"),
                                  image: nil)

    static let shortcuts = ShortcutList(
        hammerspoon: [.init(combo: "⌥⌘K", label: "Ressources raccourcis"), .init(combo: "⌃⌥⌘C", label: "Cheatsheets"),
                      .init(combo: "⌥⌘J", label: "Note du jour")],
        system: [.init(combo: "⌘`", label: "Fenêtre suivante de l'app"), .init(combo: "⌃F2", label: "Focus sur la barre des menus")])

    static let learning = LearningToday(date: "2026-11-19", weekday: true,
                                        slots: ["main": ["11:30", "12:00"], "deep": ["15:30", "16:00"]],
                                        main: .init(title: "Critère de Kelly", minutes: 15, answered: nil), deep: nil)
}
