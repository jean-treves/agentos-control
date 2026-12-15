import SwiftUI
import WidgetKit

// MARK: shared bits

private func levelColor(_ level: String) -> Color {
    switch level {
    case "ok", "good": .green
    case "warn": .orange
    case "error", "bad", "critical": .red
    default: .blue
    }
}

private struct Header: View {
    let title: String
    let symbol: String
    var body: some View {
        Label(title, systemImage: symbol).font(.caption.bold()).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// The body of a widget, or the reason it is empty.
private struct Loaded<Value: Sendable, Content: View>: View {
    let load: Load<Value>
    @ViewBuilder let content: (Value) -> Content
    var body: some View {
        switch load {
        case .ok(let value): content(value)
        case .unavailable(let why):
            Text(why).font(.callout).foregroundStyle(.secondary).frame(maxHeight: .infinity)
        }
    }
}

private func clock(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }

// MARK: AgentOS

struct AgentOSView: View {
    let entry: FeedEntry<AgentOSSnapshot>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Header(title: "AgentOS", symbol: "gauge.with.dots.needle.33percent")
            Loaded(load: entry.load) { s in
                if let health = s.health, health.available, let verdict = health.verdict {
                    Text(verdict.label).font(.headline).foregroundStyle(levelColor(verdict.level))
                    Text(gauges(health)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                if s.approvals > 0 {
                    Text("\(s.approvals) approbation\(s.approvals > 1 ? "s" : "") en attente")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
                ForEach(Array(rows(s).enumerated()), id: \.offset) { _, row in
                    Text(row).font(.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let next = s.next {
                    Text("Prochain \(clock(next.at)) · \(next.title)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .widgetURL(sectionURL(currentApprovals > 0 ? "approvals" : "apercu"))
    }

    private var currentApprovals: Int { if case .ok(let s) = entry.load { s.approvals } else { 0 } }

    private func gauges(_ h: MacHealth) -> String {
        var parts: [String] = []
        if let cpu = h.cpuPct { parts.append("CPU \(Int(cpu)) %") }
        if let mem = h.memPressurePct { parts.append("RAM \(Int(mem)) %") }
        if family != .systemSmall, let disk = h.diskFreeGb { parts.append("\(Int(disk)) Go libres") }
        if family != .systemSmall, let battery = h.batteryPct { parts.append("🔋 \(Int(battery)) %") }
        return parts.joined(separator: " · ")
    }

    private func rows(_ s: AgentOSSnapshot) -> [String] {
        let limit = family == .systemSmall ? 1 : 3
        let running = s.running.map { "▶︎ \($0.title ?? $0.command ?? "run")" }
        let recent = s.recent.map { "\(AgentOSSnapshot.frenchStatus($0.status)) · \($0.title ?? $0.command ?? "run")" }
        return Array((running + recent).prefix(limit))
    }
}

// MARK: Quota

struct QuotaView: View {
    let entry: FeedEntry<Quota>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Header(title: "Quota Claude", symbol: "speedometer")
            Loaded(load: entry.load) { q in
                if let five = q.fiveHour { WindowRow(label: "5 h", window: five) }
                if let week = q.sevenDay { WindowRow(label: "7 j", window: week) }
                Spacer(minLength: 0)
                if q.stale == true {
                    Text("Donnée périmée").font(.caption2).foregroundStyle(.orange)
                } else if let seen = q.observedAt?.date, family != .systemSmall {
                    Text("Relevé \(clock(seen))\(q.source.map { " · \($0)" } ?? "")")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .widgetURL(sectionURL("systeme"))
    }
}

private struct WindowRow: View {
    let label: String
    let window: Quota.Window
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.caption.bold())
                Spacer()
                Text("\(Int(window.usedPct.rounded())) %").font(.caption.monospacedDigit())
            }
            ProgressView(value: min(max(window.usedPct, 0), 100), total: 100)
                .tint(window.usedPct >= 90 ? .red : window.usedPct >= 70 ? .orange : .accentColor)
            if let reset = window.resetsAt?.date {
                Text("Recharge \(reset.formatted(.relative(presentation: .named)))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

// MARK: Annonces

struct AnnouncementsView: View {
    let entry: FeedEntry<Announcements>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Header(title: "Annonces", symbol: "megaphone")
            Loaded(load: entry.load) { a in
                if a.items.isEmpty { Text("Rien de neuf").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(a.items.prefix(family == .systemSmall ? 2 : 4).enumerated()), id: \.offset) { _, item in
                    Link(destination: sectionURL(item.section ?? "apercu")) { row(item) }
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(sectionURL(firstSection))
    }

    private var firstSection: String {
        if case .ok(let a) = entry.load, let section = a.items.first?.section { section } else { "apercu" }
    }

    private func row(_ item: Announcements.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Circle().fill(levelColor(item.level)).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.caption).lineLimit(1)
                if family != .systemSmall, let detail = item.detail, !detail.isEmpty {
                    Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if family != .systemSmall, let ts = item.ts?.date {
                Text(clock(ts)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Graphe du jour

struct GraphView: View {
    let entry: FeedEntry<GraphOfDay>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Loaded(load: entry.load) { g in
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) { chart(g); title(g) }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    chart(g).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 3) {
                        Header(title: "Graphe du jour", symbol: "chart.xyaxis.line")
                        title(g)
                        if let caption = g.graph.caption { Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(4) }
                        Spacer(minLength: 0)
                        if let source = g.graph.source { Text(source).font(.caption2).foregroundStyle(.tertiary).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .widgetURL(sectionURL("journal/graphes"))
    }

    @ViewBuilder private func chart(_ g: GraphOfDay) -> some View {
        if let image = g.image {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .frame(maxHeight: .infinity)
        } else {
            Image(systemName: "chart.xyaxis.line").font(.largeTitle).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func title(_ g: GraphOfDay) -> some View {
        Text(g.graph.title ?? "Graphe du jour").font(.caption.bold()).lineLimit(2)
    }
}

// MARK: Apprendre

struct LearningView: View {
    let entry: FeedEntry<LearningToday>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Header(title: "Apprendre", symbol: "graduationcap")
            Loaded(load: entry.load) { today in
                if !today.weekday {
                    Text("Pas de séance le week-end").font(.callout).foregroundStyle(.secondary)
                } else {
                    slot("Séance", today.line("main", now: entry.date), done: today.main?.answered != nil)
                    if family != .systemSmall || today.main?.answered != nil {
                        slot("Approfondissement", today.line("deep", now: entry.date), done: today.deep?.answered != nil)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(sectionURL("apprendre"))
    }

    private func slot(_ name: String, _ line: String, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(name, systemImage: done ? "checkmark.circle.fill" : "circle")
                .font(.caption.bold()).foregroundStyle(done ? .green : .primary)
            Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(family == .systemSmall ? 2 : 1)
        }
    }
}

// MARK: Raccourcis

struct ShortcutsView: View {
    let entry: FeedEntry<ShortcutList>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Header(title: "Raccourcis", symbol: "command")
            Loaded(load: entry.load) { list in
                let columns = family == .systemSmall ? 1 : 2
                let perColumn = family == .systemLarge ? 14 : 5
                let rows = Array(list.rows.prefix(columns * perColumn))
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<columns, id: \.self) { c in
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(rows.dropFirst(c * perColumn).prefix(perColumn).enumerated()), id: \.offset) { _, row in
                                ShortcutRow(item: row)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Spacer(minLength: 0)
                if list.rows.count > rows.count {
                    Text("+ \(list.rows.count - rows.count) · tout voir").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(URL(string: "agentos://raccourcis")!)
    }
}

private struct ShortcutRow: View {
    let item: ShortcutList.Item
    var body: some View {
        HStack(spacing: 6) {
            Text(item.combo).font(.caption.monospaced().bold()).lineLimit(1).fixedSize()
            Text(item.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
