import SwiftUI

/// « Résultats »: what the commands produced, per command (`GET /api/results`). Left, the commands that have
/// results; right, the selected command's results, newest first, each in full. It asks every 10 s while shown.
struct ResultsView: View {
    static let pollInterval = Duration.seconds(10)
    static let limit = 60

    @Environment(ControlModel.self) private var model
    @State private var feed = ResultsFeed(results: [])
    @State private var selected: String?
    @State private var error: String?

    var body: some View {
        HStack(spacing: 0) {
            List(feed.groups, selection: $selected) { group in
                ResultsGroupRow(group: group).tag(group.command)
            }
            .frame(width: 240)
            Divider()
            detail
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay {
            if feed.groups.isEmpty {
                ContentUnavailableView(error ?? "Aucun résultat pour l'instant : lance une commande.",
                                       systemImage: "doc.text.magnifyingglass")
                    .background(Color(nsColor: .textBackgroundColor))
            }
        }
        .overlay(alignment: .bottom) {
            if let error, !feed.groups.isEmpty {
                Text(verbatim: error).font(.caption).padding(6)
                    .background(.regularMaterial, in: Capsule()).padding(8)
            }
        }
        .task { await pollEvery(Self.pollInterval) { await refresh() } }
    }

    @ViewBuilder private var detail: some View {
        if let group = feed.group(command: selected) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(group.results.enumerated()), id: \.offset) { _, result in
                        ResultCard(result: result)
                    }
                }
                .padding(12)
            }
            .id(group.command)
        } else {
            Color.clear
        }
    }

    private func refresh() async {
        do {
            feed = ResultsFeed(results: try await model.client.results(limit: Self.limit))
            // Highlight what the right pane shows: the first command until JT picks one, or when his has gone.
            if !feed.groups.contains(where: { $0.command == selected }) { selected = feed.groups.first?.command }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The command's title, when its latest result came, and that result's status.
private struct ResultsGroupRow: View {
    let group: ResultsFeed.Group

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: group.title).font(.headline)
            if let latest = group.latest {
                Text(verbatim: ResultsFeed.relative(latest.when)).font(.caption).foregroundStyle(.secondary)
                ResultStatusLabel(status: ResultStatus(latest.status))
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// A status dot and its word: the colour never says it alone.
private struct ResultStatusLabel: View {
    let status: ResultStatus

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(verbatim: status.label).font(.caption)
        }
    }

    private var color: Color {
        switch status.tone {
        case .good: .green
        case .active: .blue
        case .bad: .red
        case .neutral: .secondary
        }
    }
}

/// One result: date, status, kind, run, and the full text, selectable, with a button that copies it.
private struct ResultCard: View {
    let result: ResultEntry
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(verbatim: result.date.map { $0.formatted(date: .abbreviated, time: .standard) } ?? result.when)
                    .font(.subheadline.bold())
                ResultStatusLabel(status: ResultStatus(result.status))
                if !result.kind.isEmpty {
                    Text(verbatim: result.kind == "receipt" ? "reçu" : result.kind)
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let runId = result.runId {
                    Text(verbatim: "run \(runId.prefix(8))").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                Button(copied ? "Copié" : "Copier") {
                    StorageSummary.copy(result.text)
                    copied = true
                }
                .controlSize(.small)
            }
            Text(verbatim: result.text.isEmpty ? "(aucun texte)" : result.text)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}
