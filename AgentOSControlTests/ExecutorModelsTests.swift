import Foundation
import Testing
@testable import AgentOSControl

@Suite struct ExecutorModelsTests {
    /// Two rows as `GET /api/models/executors?days=7` serves them (2026-12-16): a priced model, and the
    /// `auto:smart` router whose catalogue fields are all null.
    static let fixture = Data("""
    {"available": true, "days": 7, "models": [
      {"id": "deepseek/deepseek-v4.1-flash-1017", "platform": "openrouter",
       "display_name": "DeepSeek V4.1 Flash 1017 (OpenRouter, payant)", "context_window": 1048576,
       "supports_tools": true, "rpm_limit": null, "rpd_limit": null, "tpm_limit": null,
       "monthly_token_budget": "paid · OpenRouter credits", "input_per_m": 0.045, "cache_input_per_m": 0.0025,
       "output_per_m": 0.25, "benchmark": "DeepSWE v1.1 74.2 (arXiv 2609.19969)", "verdict": "validé",
       "note": "run e7b4c175 vert, 81 s", "is_default": false, "requests": 66, "ok_rate": 1.0,
       "input_tokens": 1521397, "output_tokens": 36238, "p50_latency_ms": 1894, "cost_usd_ceiling": 0.077522365},
      {"id": "auto:smart", "platform": null, "display_name": null, "context_window": null, "supports_tools": null,
       "rpm_limit": null, "rpd_limit": null, "tpm_limit": null, "monthly_token_budget": null, "input_per_m": null,
       "cache_input_per_m": null, "output_per_m": null, "benchmark": "", "verdict": null, "note": "",
       "is_default": false, "requests": 0, "ok_rate": null, "input_tokens": 0, "output_tokens": 0,
       "p50_latency_ms": null, "cost_usd_ceiling": null}
    ]}
    """.utf8)

    static func row(_ id: String, verdict: String?, requests: Int = 0) -> ExecutorModels.Row {
        ExecutorModels.Row(
            id: id, platform: nil, displayName: nil, contextWindow: nil, supportsTools: nil, rpmLimit: nil,
            rpdLimit: nil, tpmLimit: nil, monthlyTokenBudget: nil, inputPerM: nil, cacheInputPerM: nil,
            outputPerM: nil, benchmark: nil, verdict: verdict, note: nil, isDefault: nil, requests: requests,
            okRate: nil, inputTokens: nil, outputTokens: nil, p50LatencyMs: nil, costUsdCeiling: nil)
    }

    @Test func decodesPricedRowAndAllNullRouter() throws {
        // HostClient's decoder converts snake_case keys: a property named `input_per_m` never matched and every
        // price showed « — » on screen while this test, on a plain decoder, passed (2026-12-16).
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let models = try decoder.decode(ExecutorModels.self, from: Self.fixture)
        #expect(models.available && models.days == 7 && models.models?.count == 2)
        let deepseek = try #require(models.models?.first)
        #expect(deepseek.inputPerM == 0.045 && deepseek.verdict == "validé" && deepseek.requests == 66)
        #expect(deepseek.monthlyTokenBudget == "paid · OpenRouter credits")
        let router = try #require(models.models?.last)
        #expect(router.id == "auto:smart" && router.verdict == nil && router.platform == nil)
        #expect(ModelsPresentation.price(router.inputPerM) == "—")
        #expect(ModelsPresentation.limits(router) == "—")
    }

    @Test func formatsPricesCostsAndContext() {
        #expect(ModelsPresentation.price(0.045) == "0,045 $")
        #expect(ModelsPresentation.price(0.0025) == "0,0025 $")
        #expect(ModelsPresentation.price(0.6) == "0,60 $")
        #expect(ModelsPresentation.price(nil) == "—")
        #expect(ModelsPresentation.cost(0.0054) == "< 0,01 $")
        #expect(ModelsPresentation.cost(0.077522365) == "0,08 $")
        #expect(ModelsPresentation.cost(nil) == "—")
        #expect(ModelsPresentation.context(1048576) == "1 M")
        #expect(ModelsPresentation.context(131072) == "131 k")
        #expect(ModelsPresentation.context(nil) == "—")
    }

    @Test func formatsSuccessLatencyAndLimits() {
        #expect(ModelsPresentation.success(0.9579) == "95 %")
        #expect(ModelsPresentation.success(nil) == "—")
        #expect(ModelsPresentation.latency(697) == "697 ms")
        #expect(ModelsPresentation.latency(6728) == "6,7 s")
        #expect(ModelsPresentation.latency(nil) == "—")
        let row = ExecutorModels.Row(
            id: "nemotron", platform: "nvidia", displayName: nil, contextWindow: nil, supportsTools: nil,
            rpmLimit: 40, rpdLimit: 1000, tpmLimit: nil, monthlyTokenBudget: "free · 40 RPM",
            inputPerM: nil, cacheInputPerM: nil, outputPerM: nil, benchmark: nil, verdict: "défaut",
            note: nil, isDefault: true, requests: 0, okRate: nil, inputTokens: nil, outputTokens: nil,
            p50LatencyMs: nil, costUsdCeiling: nil)
        #expect(ModelsPresentation.limits(row) == "40 rpm · 1 000 rpd · free · 40 RPM")
    }

    /// Within a verdict the host's order wins: it is `executor_models`, JT's priority (2026-12-16: DeepSeek 1214
    /// above 1017 though it served far fewer requests).
    @Test func sortsByVerdictThenKeepsTheHostsPriorityOrder() {
        let rows = [
            Self.row("a", verdict: "écarté"), Self.row("b", verdict: nil), Self.row("c", verdict: "à l'essai", requests: 1),
            Self.row("d", verdict: "validé"), Self.row("e", verdict: "défaut"), Self.row("f", verdict: "à l'essai", requests: 7),
        ]
        #expect(ModelsPresentation.sorted(rows).map(\.id) == ["e", "d", "c", "f", "a", "b"])
    }
}
