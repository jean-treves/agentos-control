import Foundation

/// `GET /api/models/executors?days=7`: Hermès' executor models, their catalogue facts (prices, limits,
/// verdict) joined with what they did over the last `days` days. The `auto:smart` router row is almost all null.
nonisolated struct ExecutorModels: Decodable, Sendable {
    let available: Bool
    let days: Int?
    let models: [Row]?
    let reason: String?

    nonisolated struct Row: Decodable, Sendable, Identifiable {
        let id: String
        let platform: String?
        let display_name: String?
        let context_window: Int?
        let supports_tools: Bool?
        let rpm_limit: Int?
        let rpd_limit: Int?
        let tpm_limit: Int?
        /// Free text, e.g. "paid · OpenRouter credits".
        let monthly_token_budget: String?
        let input_per_m: Double?
        let cache_input_per_m: Double?
        let output_per_m: Double?
        let benchmark: String?
        /// "défaut", "validé", "à l'essai", "écarté" or null.
        let verdict: String?
        let note: String?
        let is_default: Bool?
        let requests: Int?
        let ok_rate: Double?
        let input_tokens: Int?
        let output_tokens: Int?
        let p50_latency_ms: Int?
        /// Upper bound of the spend over the window, from list prices (cache reads billed as full input).
        let cost_usd_ceiling: Double?

        // Sort keys for the table's columns: a null sorts after every value when ascending.
        static let verdictOrder = ["défaut", "validé", "à l'essai", "écarté"]
        var verdictRank: Int { verdict.flatMap(Self.verdictOrder.firstIndex) ?? Self.verdictOrder.count }
        var nameKey: String { display_name ?? id }
        var inputKey: Double { input_per_m ?? .infinity }
        var cacheKey: Double { cache_input_per_m ?? .infinity }
        var outputKey: Double { output_per_m ?? .infinity }
        var contextKey: Int { context_window ?? 0 }
        /// No rpm limit (paid models) sorts as the loosest.
        var rpmKey: Int { rpm_limit ?? .max }
        var requestsKey: Int { requests ?? 0 }
        var successKey: Double { ok_rate ?? -1 }
        var latencyKey: Int { p50_latency_ms ?? .max }
        var costKey: Double { cost_usd_ceiling ?? -1 }
    }
}
