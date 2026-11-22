import SwiftUI

/// Dashboard card showing the most recent run with status and details.
struct LastRunCard: View {
    @Environment(ControlModel.self) private var model
    @State private var runSummary: LastRunSummary?
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dernier run").font(.headline)
                if let runSummary, let status = runSummary.status {
                    let pill = LastRunPresentation.pillStyle(for: status)
                    let bgColor: NSColor = switch pill.color {
                        case .green: .systemGreen
                        case .orange: .systemOrange
                        case .red: .systemRed
                        case .gray: .gray
                    }
                    HStack(spacing: 4) {
                        Text(verbatim: pill.label).font(.caption2.bold()).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color(nsColor: bgColor), in: Capsule())
                }
                if let ended = runSummary?.ended_at, let relTime = LastRunPresentation.relativeTime(from: ended) {
                    Text(verbatim: relTime).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let runSummary, let lines = runSummary.lines, !lines.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.prefix(10).enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line).font(.callout).lineLimit(.max)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .topLeading)

                HStack(spacing: 8) {
                    Spacer()
                    Button("Ouvrir dans Runs") {
                        model.request(section: .runs)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 8)
            } else if loadError == nil && runSummary == nil {
                Text("Aucun run délégué pour l'instant.").font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else if let error = loadError {
                Text(verbatim: error).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Le host ne publie pas encore ce flux.").font(.caption).foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        .task { await pollEvery(.seconds(30)) { await loadRunSummary() } }
    }

    private func loadRunSummary() async {
        do {
            runSummary = try await model.client.lastRunSummary()
            loadError = nil
        } catch HostError.notFound {
            runSummary = nil
            loadError = "Le host ne publie pas encore ce flux."
        } catch {
            runSummary = nil
            loadError = error.localizedDescription
        }
    }
}
