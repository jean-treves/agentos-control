import SwiftUI

/// « Modifs »: a live feed of the code edits agents make, one column, newest at the end (`GET /api/edits`,
/// kernel/edit_feed.py). The host builds the diff lines, the app lays them out; it asks every 3 s while the section
/// is on screen, from the cursor the previous answer gave.
struct ModifsView: View {
    static let pollInterval = Duration.seconds(3)
    static let pageSize = 200

    @Environment(ControlModel.self) private var model
    @State private var feed = EditsFeed()
    @State private var error: String?
    @State private var follow = ScrollFollow()
    @State private var position = ScrollPosition()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(Array(feed.events.enumerated()), id: \.element.id) { index, event in
                    ModifsEventView(event: event, showsProject: index == 0 || feed.events[index - 1].project != event.project)
                }
            }
            .padding(8)
        }
        .followsEnd($follow, position: $position)
        .background(Color(nsColor: .textBackgroundColor))
        .overlay {
            if feed.events.isEmpty {
                ContentUnavailableView(error ?? "Aucune modification", systemImage: "pencil.line")
            }
        }
        .overlay(alignment: .bottom) {
            if let error, !feed.events.isEmpty {
                Text(verbatim: error).font(.caption).padding(6)
                    .background(.regularMaterial, in: Capsule()).padding(8)
            }
        }
        .task { await pollEvery(Self.pollInterval) { await refresh() } }
    }

    private func refresh() async {
        do {
            let page = try await model.client.edits(afterSeq: feed.lastSeq, limit: Self.pageSize)
            feed.fold(page: page)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A project header when the project changes, then the edit: file, tool, time, session, and its diff lines.
private struct ModifsEventView: View {
    let event: EditEvent
    let showsProject: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if showsProject {
                Text(verbatim: event.project).font(.headline).padding(.top, 10)
            }
            Text(verbatim: "\(event.file) · \(event.tool) · \(event.clock()) · \(event.session)")
                .font(.system(.caption, design: .monospaced).bold())
                .padding(.top, 6)
            if event.masked {
                DiffLineRow(line: DiffLine(kind: "meta", text: "(contenu masqué)", file: nil))
            }
            ForEach(Array(event.lines.enumerated()), id: \.offset) { _, line in DiffLineRow(line: line) }
            if event.truncated {
                DiffLineRow(line: DiffLine(kind: "meta", text: "… tronqué", file: nil))
            }
        }
    }
}
