import SwiftUI
import WidgetKit

struct FeedEntry<Value: Sendable>: TimelineEntry {
    let date: Date
    let load: Load<Value>
}

/// One provider for every widget: fetch now, show it, fetch again in 15 minutes.
struct FeedProvider<Value: Sendable>: TimelineProvider {
    let sample: Value
    let fetch: @Sendable () async -> Load<Value>

    func placeholder(in context: Context) -> FeedEntry<Value> { FeedEntry(date: .now, load: .ok(sample)) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (FeedEntry<Value>) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        let fetch = fetch
        Task { completion(FeedEntry(date: .now, load: await fetch())) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<FeedEntry<Value>>) -> Void) {
        let fetch = fetch
        Task {
            let entry = FeedEntry(date: .now, load: await fetch())
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(HostFeed.refresh))))
        }
    }
}

/// `agentos://section/<id>[/<page>]`, opened by the app (DeepLink).
func sectionURL(_ path: String) -> URL { URL(string: "agentos://section/\(path)")! }

@main
struct AgentOSWidgetBundle: WidgetBundle {
    var body: some Widget {
        AgentOSWidget()
        QuotaWidget()
        AnnouncementsWidget()
        GraphWidget()
        LearningWidget()
        ShortcutsWidget()
    }
}

struct AgentOSWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agentos.health",
                            provider: FeedProvider(sample: Samples.agentOS) { await HostFeed.agentOS() }) {
            AgentOSView(entry: $0).widgetFrame()
        }
        .configurationDisplayName("AgentOS")
        .description("Santé du Mac, runs, approbations et prochain créneau.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuotaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agentos.quota",
                            provider: FeedProvider(sample: Samples.quota) { await HostFeed.get(Quota.self, "/api/quota") }) {
            QuotaView(entry: $0).widgetFrame()
        }
        .configurationDisplayName("Quota Claude")
        .description("Fenêtres de 5 h et de 7 jours.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct AnnouncementsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agentos.announcements",
                            provider: FeedProvider(sample: Samples.announcements) {
                                await HostFeed.get(Announcements.self, "/api/announcements?limit=4")
                            }) {
            AnnouncementsView(entry: $0).widgetFrame()
        }
        .configurationDisplayName("Annonces")
        .description("Ce qu'AgentOS a fait récemment.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct GraphWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agentos.graph",
                            provider: FeedProvider(sample: Samples.graph) { await HostFeed.graph() }) {
            GraphView(entry: $0).widgetFrame()
        }
        .configurationDisplayName("Graphe du jour")
        .description("Le graphe mis en avant par le journal.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LearningWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agentos.learning",
                            provider: FeedProvider(sample: Samples.learning) {
                                await HostFeed.get(LearningToday.self, "/api/learning/today")
                            }) {
            LearningView(entry: $0).widgetFrame()
        }
        .configurationDisplayName("Apprendre")
        .description("La séance du jour (11:30–12:00) et l'approfondissement.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// The shortcut list; a click opens the full window (⌥⌘K) through the app (`agentos://raccourcis`).
struct ShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agentos.shortcuts",
                            provider: FeedProvider(sample: Samples.shortcuts) {
                                await HostFeed.get(ShortcutList.self, HostFeed.shortcutsURL)
                            }) {
            ShortcutsView(entry: $0).widgetFrame()
        }
        .configurationDisplayName("Raccourcis")
        .description("Les raccourcis disponibles ; un clic ouvre la fenêtre des raccourcis.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private extension View {
    func widgetFrame() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(.background, for: .widget)
    }
}
