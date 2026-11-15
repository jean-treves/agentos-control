import Charts
import SwiftUI

/// « Système »: how the Mac is doing right now (`GET /api/activity`), modelled on a compact activity monitor.
/// The data comes from the desktop widget; hidden or asleep, it stops and the section says so instead of
/// showing stale numbers. It asks every 5 s while shown.
struct SystemView: View {
    static let pollInterval = Duration.seconds(5)

    @Environment(ControlModel.self) private var model
    @State private var activity: Activity?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let activity, !ActivitySummary.isUnavailable(activity) {
                    SystemContent(activity: activity)
                } else {
                    ContentUnavailableView(error ?? ActivitySummary.unavailableMessage, systemImage: "cpu")
                        .frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(16)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task { await pollEvery(Self.pollInterval) { await refresh() } }
    }

    /// A failed ask drops the last answer: nothing stale on screen.
    private func refresh() async {
        do {
            activity = try await model.client.activity()
            error = nil
        } catch {
            activity = nil
            self.error = error.localizedDescription
        }
    }
}

private struct SystemContent: View {
    let activity: Activity

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SystemHeadline(verdict: activity.verdict)
            HStack(alignment: .top, spacing: 12) {
                ForEach(ActivitySummary.tiles(activity), id: \.title) { SystemTile(tile: $0) }
            }
            SystemFacts(facts: ActivitySummary.facts(activity))
            VStack(alignment: .leading, spacing: 8) {
                Text("Plus gourmandes").font(.headline)
                HStack(alignment: .top, spacing: 16) {
                    SystemBars(title: "CPU", bars: ActivitySummary.bars(activity.topCpu, unit: .percent))
                    SystemBars(title: "GPU", bars: ActivitySummary.bars(activity.topGpu, unit: .percent))
                    SystemBars(title: "RAM", bars: ActivitySummary.bars(activity.topRam, unit: .gigabytes))
                }
            }
        }
    }
}

private extension ActivitySummary.Level {
    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}

private struct SystemHeadline: View {
    let verdict: Activity.Verdict?

    var body: some View {
        let tone = ActivitySummary.VerdictTone(level: verdict?.level ?? "")
        VStack(alignment: .leading, spacing: 4) {
            Label(ActivitySummary.headline(verdict), systemImage: tone.symbol)
                .font(.title3.bold())
                .foregroundStyle(color(tone))
            if let reasons = verdict?.reasons, !reasons.isEmpty {
                Text(verbatim: reasons.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func color(_ tone: ActivitySummary.VerdictTone) -> Color {
        switch tone {
        case .good: .green
        case .warning: .orange
        case .bad: .red
        case .unknown: .secondary
        }
    }
}

/// Title, the big current value with its level (icon and word), a detail line, and the history chart on 0...100.
private struct SystemTile: View {
    let tile: ActivitySummary.Tile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = tile.level?.color ?? .secondary
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: tile.title).font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: tile.valueText).font(.system(size: 34, weight: .semibold)).monospacedDigit()
                if let level = tile.level {
                    Label(level.label, systemImage: level.symbol).font(.caption).foregroundStyle(color)
                }
            }
            Text(verbatim: tile.detail.isEmpty ? " " : tile.detail).font(.caption).foregroundStyle(.secondary)
            chart(color: color)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private func chart(color: Color) -> some View {
        Chart(Array(tile.series.enumerated()), id: \.offset) { index, value in
            AreaMark(x: .value("Temps", index), y: .value(tile.title, value)).foregroundStyle(color.opacity(0.2))
            LineMark(x: .value("Temps", index), y: .value(tile.title, value)).foregroundStyle(color)
        }
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { AxisGridLine(); AxisValueLabel() }
        }
        .animation(reduceMotion ? nil : .default, value: tile.series)
        .frame(height: 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.accessibilityLabel)
    }
}

private struct SystemFacts: View {
    let facts: [ActivitySummary.Fact]

    var body: some View {
        HStack(spacing: 24) {
            ForEach(facts, id: \.label) { fact in
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: fact.label).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: fact.value).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One column of the heaviest apps: the name and the value written on the row, a bar under them.
private struct SystemBars: View {
    let title: String
    let bars: [ActivitySummary.Bar]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(.subheadline.bold())
            if bars.isEmpty {
                Text("Aucune donnée").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(verbatim: bar.name).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: bar.value).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    GeometryReader { proxy in
                        Capsule().fill(Color.accentColor.opacity(0.7))
                            .frame(width: max(2, proxy.size.width * bar.fraction))
                    }
                    .frame(height: 4)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
