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
        let displayName: String?
        let contextWindow: Int?
        let supportsTools: Bool?
        let rpmLimit: Int?
        let rpdLimit: Int?
        let tpmLimit: Int?
        /// Free text, e.g. "paid · OpenRouter credits".
        let monthlyTokenBudget: String?
        let inputPerM: Double?
        let cacheInputPerM: Double?
        let outputPerM: Double?
        let benchmark: String?
        /// "défaut", "validé", "à l'essai", "écarté" or null.
        let verdict: String?
        let note: String?
        let isDefault: Bool?
        let requests: Int?
        let okRate: Double?
        let inputTokens: Int?
        let outputTokens: Int?
        let p50LatencyMs: Int?
        /// Upper bound of the spend over the window, from list prices (cache reads billed as full input).
        let costUsdCeiling: Double?

        // Sort keys for the table's columns: a null sorts after every value when ascending.
        static let verdictOrder = ["défaut", "validé", "à l'essai", "écarté"]
        var verdictRank: Int { verdict.flatMap(Self.verdictOrder.firstIndex) ?? Self.verdictOrder.count }
        var nameKey: String { displayName ?? id }
        var inputKey: Double { inputPerM ?? .infinity }
        var cacheKey: Double { cacheInputPerM ?? .infinity }
        var outputKey: Double { outputPerM ?? .infinity }
        var contextKey: Int { contextWindow ?? 0 }
        /// No rpm limit (paid models) sorts as the loosest.
        var rpmKey: Int { rpmLimit ?? .max }
        var requestsKey: Int { requests ?? 0 }
        var successKey: Double { okRate ?? -1 }
        var latencyKey: Int { p50LatencyMs ?? .max }
        var costKey: Double { costUsdCeiling ?? -1 }
    }
}
