import SwiftUI

/// Dashboard card showing top 5 models by requests in the last 24 hours.
struct ModelsUsageCard: View {
    @Environment(ControlModel.self) private var model
    @State private var usage: ModelsUsage?
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Modèles · 24 h").font(.headline)

            if let usage, usage.available {
                let presentation = ModelsUsagePresentation.present(usage)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(presentation.models) { model in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: model.shortName).font(.caption.bold())
                                Text(verbatim: model.platform).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            HStack(spacing: 4) {
                                Text(verbatim: "\(model.requests)").font(.caption).monospacedDigit()
                                Text(verbatim: "(\(model.successPercent)%)").font(.caption2)
                                    .foregroundStyle(model.successColor == "green" ? .green : .orange)
                            }
                        }
                        .font(.caption)
                        GeometryReader { proxy in
                            Capsule().fill(Color.accentColor.opacity(0.5))
                                .frame(width: proxy.size.width * 0.3)  // Placeholder bar width
                        }
                        .frame(height: 4)
                    }
                    if presentation.otherCount > 0 {
                        Text(verbatim: "Autres : \(ModelsUsagePresentation.formatted(presentation.otherCount)) modèles")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(verbatim: presentation.footerText).font(.caption).foregroundStyle(.secondary)
            } else if let reason = loadError ?? usage?.reason {
                Text(verbatim: reason).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Le host ne publie pas encore ce flux.").font(.caption).foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        .task { await pollEvery(.seconds(60)) { await loadUsage() } }
    }

    private func loadUsage() async {
        do {
            usage = try await model.client.modelsUsage(hours: 24)
            loadError = nil
        } catch HostError.notFound {
            usage = ModelsUsage(available: false, hours: nil, total: nil, models: nil, reason: "Le host ne publie pas encore ce flux.")
            loadError = nil
        } catch {
            usage = nil
            loadError = error.localizedDescription
        }
    }
}
