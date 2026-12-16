import SwiftUI

/// Formatting of the Modèles tab: French decimals, "—" for what the catalogue leaves null.
enum ModelsPresentation {
    static let none = "—"

    private static func decimal(_ value: Double, min: Int, max: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = min
        formatter.maximumFractionDigits = max
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// A price per million tokens: "0,045 $", "0,60 $".
    static func price(_ perMillion: Double?) -> String {
        perMillion.map { "\(decimal($0, min: 2, max: 4)) $" } ?? none
    }

    /// A spend in dollars, cents at most: "0,08 $", "< 0,01 $".
    static func cost(_ dollars: Double?) -> String {
        guard let dollars else { return none }
        return dollars > 0 && dollars < 0.01 ? "< 0,01 $" : "\(decimal(dollars, min: 2, max: 2)) $"
    }

    /// A context window: "1 M", "131 k".
    static func context(_ tokens: Int?) -> String {
        guard let tokens else { return none }
        if tokens >= 1_000_000 { return "\(decimal(Double(tokens) / 1_000_000, min: 0, max: 1)) M" }
        if tokens >= 1_000 { return "\(decimal(Double(tokens) / 1_000, min: 0, max: 0)) k" }
        return "\(tokens)"
    }

    /// Share of calls that succeeded, truncated like the Aperçu card: "95 %".
    static func success(_ rate: Double?) -> String {
        rate.map { "\(Int($0 * 100)) %" } ?? none
    }

    /// Median latency: "697 ms", "6,7 s".
    static func latency(_ ms: Int?) -> String {
        guard let ms else { return none }
        return ms < 1_000 ? "\(ms) ms" : "\(decimal(Double(ms) / 1_000, min: 1, max: 1)) s"
    }

    /// Rate limits and budget: "40 rpm · 1 000 rpd · free · 40 RPM".
    static func limits(_ row: ExecutorModels.Row) -> String {
        let parts = [
            row.rpmLimit.map { "\(ModelsUsagePresentation.formatted($0)) rpm" },
            row.rpdLimit.map { "\(ModelsUsagePresentation.formatted($0)) rpd" },
            row.tpmLimit.map { "\(ModelsUsagePresentation.compactFormatted($0)) tpm" },
            row.monthlyTokenBudget.flatMap { $0.isEmpty ? nil : $0 },
        ].compactMap(\.self)
        return parts.isEmpty ? none : parts.joined(separator: " · ")
    }

    /// The default order: défaut, validé, à l'essai, écarté, then no verdict; within each, the host's order, which
    /// is `executor_models`, JT's priority list.
    static func sorted(_ rows: [ExecutorModels.Row]) -> [ExecutorModels.Row] {
        rows.enumerated().sorted { ($0.element.verdictRank, $0.offset) < ($1.element.verdictRank, $1.offset) }
            .map(\.element)
    }

    static func nonEmpty(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return none }
        return text
    }
}

private typealias Row = ExecutorModels.Row

/// Modèles (Runs hub): the models Hermès can run on, their prices, limits and last 7 days of use.
struct ModelsView: View {
    @Environment(ControlModel.self) private var model
    @State private var models: ExecutorModels?
    @State private var loadError: String?
    @State private var selection: ExecutorModels.Row.ID?
    @State private var sortOrder: [KeyPathComparator<ExecutorModels.Row>] = []

    var body: some View {
        Group {
            if let models, models.available, let rows = models.models {
                table(rows)
            } else if let reason = loadError ?? models?.reason {
                ContentUnavailableView("Modèles indisponibles", systemImage: "square.stack.3d.up",
                                       description: Text(verbatim: reason))
            } else {
                ProgressView()
            }
        }
        .task { await pollEvery(.seconds(60)) { await load() } }
    }

    private func table(_ rows: [ExecutorModels.Row]) -> some View {
        let ordered = ModelsPresentation.sorted(rows)
        let shown = sortOrder.isEmpty ? ordered : ordered.sorted(using: sortOrder)
        return Table(shown, selection: $selection, sortOrder: $sortOrder) {
            Group {
                TableColumn("Modèle", value: \Row.nameKey) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.nameKey)
                        Text(verbatim: [row.platform, row.id as String?].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .width(min: 180, ideal: 260)
                TableColumn("Verdict", value: \Row.verdictRank) { VerdictPill(verdict: $0.verdict) }
                TableColumn("$/M entrée", value: \Row.inputKey) { Text(verbatim: ModelsPresentation.price($0.inputPerM)) }
                TableColumn("$/M cache", value: \Row.cacheKey) { Text(verbatim: ModelsPresentation.price($0.cacheInputPerM)) }
                TableColumn("$/M sortie", value: \Row.outputKey) { Text(verbatim: ModelsPresentation.price($0.outputPerM)) }
                TableColumn("Contexte", value: \Row.contextKey) { Text(verbatim: ModelsPresentation.context($0.contextWindow)) }
            }
            Group {
                TableColumn("Limites", value: \Row.rpmKey) { row in
                    Text(verbatim: ModelsPresentation.limits(row)).help(ModelsPresentation.limits(row))
                }
                .width(min: 120, ideal: 180)
                TableColumn("Appels 7 j", value: \Row.requestsKey) {
                    Text(verbatim: ModelsUsagePresentation.formatted($0.requestsKey))
                }
                TableColumn("Succès", value: \Row.successKey) { Text(verbatim: ModelsPresentation.success($0.okRate)) }
                TableColumn("p50", value: \Row.latencyKey) { Text(verbatim: ModelsPresentation.latency($0.p50LatencyMs)) }
                TableColumn("Coût plafond 7 j", value: \Row.costKey) {
                    Text(verbatim: ModelsPresentation.cost($0.costUsdCeiling))
                }
            }
        }
        .monospacedDigit()
        .safeAreaInset(edge: .bottom) {
            if let row = shown.first(where: { $0.id == selection }) { detail(row) }
        }
    }

    private func detail(_ row: ExecutorModels.Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: row.nameKey).font(.headline)
            LabeledContent("Benchmark") { Text(verbatim: ModelsPresentation.nonEmpty(row.benchmark)).textSelection(.enabled) }
            LabeledContent("Note") { Text(verbatim: ModelsPresentation.nonEmpty(row.note)).textSelection(.enabled) }
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    private func load() async {
        do {
            models = try await model.client.executorModels(days: 7)
            loadError = nil
        } catch HostError.notFound {
            models = ExecutorModels(available: false, days: nil, models: nil, reason: "Le host ne publie pas encore ce flux.")
            loadError = nil
        } catch {
            models = nil
            loadError = error.localizedDescription
        }
    }
}

/// The verdict as a coloured capsule; nothing for a model without one.
private struct VerdictPill: View {
    let verdict: String?

    private var color: Color {
        switch verdict {
        case "défaut": .blue
        case "validé": .green
        case "à l'essai": .orange
        default: .secondary
        }
    }

    var body: some View {
        if let verdict {
            Text(verbatim: verdict)
                .font(.caption.bold())
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(color.opacity(0.15)))
        }
    }
}
