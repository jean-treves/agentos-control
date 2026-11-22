import Foundation

/// `GET /api/models/usage?hours=24`: how many tokens and requests were used by each model.
nonisolated struct ModelsUsage: Decodable, Sendable {
    let available: Bool
    let hours: Int?
    let total: Usage?
    let models: [ModelRow]?
    let reason: String?

    nonisolated struct Usage: Decodable, Sendable {
        let requests: Int
        let ok: Int
        let input_tokens: Int
        let output_tokens: Int
    }

    nonisolated struct ModelRow: Decodable, Sendable, Identifiable {
        let platform: String
        let model: String
        let requests: Int
        let ok: Int
        let input_tokens: Int
        let output_tokens: Int
        let avg_latency_ms: Int

        var id: String { "\(platform)/\(model)" }
    }
}

/// `GET /api/runs/last-summary`: the most recent run for the dashboard.
nonisolated struct LastRunSummary: Decodable, Sendable {
    let run_id: String?
    let task_id: String?
    let status: String?
    let title: String?
    let ended_at: String?
    let lines: [String]?
}
