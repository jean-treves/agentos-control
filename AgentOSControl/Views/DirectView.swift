import AppKit
import SwiftUI

/// « Direct »: the lines `agentos tail` prints in tmux, two columns, Claude and Hermès (spec §17.7). The host
/// builds the lines (`GET /api/tail`, kernel/tail.py), the app only lays them out; it asks every 3 s while the
/// section is on screen, from the cursor the previous answer gave.
struct DirectView: View {
    static let pollInterval = Duration.seconds(3)
    /// The host's cap per ask. The first ask (cursor 0) gets this many of the newest lines.
    static let pageSize = 500

    @Environment(ControlModel.self) private var model
    @State private var feed = TailFeed()
    @State private var error: String?
    @State private var copied: String?

    var body: some View {
        HSplitView {
            DirectColumn(engine: .claude, lines: feed.lines(.claude), onSelect: select)
            DirectColumn(engine: .hermes, lines: feed.lines(.hermes), onSelect: select)
        }
        .overlay {
            if TailEngine.allCases.allSatisfy({ feed.lines($0).isEmpty }) {
                ContentUnavailableView(error ?? "Aucune activité", systemImage: "waveform.path.ecg")
            }
        }
        .overlay(alignment: .bottom) {
            if let note {
                Text(verbatim: note).font(.caption).padding(6)
                    .background(.regularMaterial, in: Capsule()).padding(8)
            }
        }
        .task { await pollEvery(Self.pollInterval) { await refresh() } }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = nil
        }
    }

    /// The copy confirmation, else the last failure while lines are still on screen.
    private var note: String? {
        if let copied { return "Run \(copied) copié" }
        return TailEngine.allCases.contains(where: { !feed.lines($0).isEmpty }) ? error : nil
    }

    private func refresh() async {
        do {
            var page: TailPage
            var before: Int
            repeat {
                before = feed.lastSeq
                page = try await model.client.tail(afterSeq: before, limit: Self.pageSize)
                feed.apply(page)
                // A full page means more is waiting: ask again now rather than crawl 500 lines per 3 s.
                // `before` guards a host that keeps answering full pages without moving its cursor.
            } while page.lines.count == Self.pageSize && feed.lastSeq > before
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func select(_ line: TailLine) {
        Self.copyRun(line)
        copied = line.run
    }

    /// Runs holds `/api/runs` ids, not the kernel ids the journal shows (a Hermès run is `run_…` there), so no cheap
    /// seam opens the run: a click copies its 8 characters, which `agentos tail <run>` takes.
    static func copyRun(_ line: TailLine, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(line.run, forType: .string)
    }
}

/// One engine's lines as a terminal: following its end until JT scrolls up (`ScrollFollow`, as the dialogue panes).
private struct DirectColumn: View {
    let engine: TailEngine
    let lines: [TailLine]
    let onSelect: (TailLine) -> Void
    @State private var follow = ScrollFollow()
    @State private var position = ScrollPosition()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: engine.title).font(.headline)
                Spacer()
                Text(verbatim: follow.isFollowing ? "suivi" : "suivi suspendu").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(lines) { line in
                        DirectRow(line: line).onTapGesture { onSelect(line) }
                    }
                }
                .padding(4)
            }
            .followsEnd($follow, position: $position)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .padding(6)
        .frame(minWidth: 280)
    }
}

/// Clock, run, type and summary. Plain `Text(verbatim:)`: a summary is whatever a tool printed, never Markdown or
/// a link; its next line, if it wraps, stays under the summary.
private struct DirectRow: View {
    let line: TailLine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: line.clock()).foregroundStyle(.secondary).fixedSize()
            Text(verbatim: line.run).foregroundStyle(.secondary).fixedSize()
            Text(verbatim: line.type).fixedSize()
            Text(verbatim: line.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(line.accent.color)
        .contentShape(Rectangle())
        .help("Clic : copie l'identifiant du run (\(line.run)), pour agentos tail")
    }
}

private extension TailLine.Accent {
    var color: Color {
        switch self {
        case .green: .green
        case .secondary: .secondary
        case .blue: .blue
        case .orange: .orange
        case .red: .red
        }
    }
}
