import Testing
@testable import AgentOSControl

@Suite struct ModelsUsagePresentationTests {
    @Test func formatsFrenchThousandsSeparator() {
        #expect(ModelsUsagePresentation.formatted(4500000) == "4 500 000")
        #expect(ModelsUsagePresentation.formatted(260) == "260")
        #expect(ModelsUsagePresentation.formatted(0) == "0")
    }

    @Test func formatsLargeNumbersWithKOrM() {
        #expect(ModelsUsagePresentation.compactFormatted(4500000) == "4,5 M")
        #expect(ModelsUsagePresentation.compactFormatted(105000) == "105 k")
        #expect(ModelsUsagePresentation.compactFormatted(45000) == "45 k")
        #expect(ModelsUsagePresentation.compactFormatted(1000) == "1 k")
        #expect(ModelsUsagePresentation.compactFormatted(999) == "999")
        #expect(ModelsUsagePresentation.compactFormatted(0) == "0")
    }

    @Test func extractsShortModelName() {
        #expect(ModelsUsagePresentation.shortName("nvidia/poolside/laguna-s-2.1") == "laguna-s-2.1")
        #expect(ModelsUsagePresentation.shortName("poolside/laguna-xs-2.1") == "laguna-xs-2.1")
        #expect(ModelsUsagePresentation.shortName("claude-opus") == "claude-opus")
    }

    @Test func calculatesSuccessPercentage() {
        #expect(ModelsUsagePresentation.successPercent(ok: 220, total: 260) == 84)  // 84.6% → 84
        #expect(ModelsUsagePresentation.successPercent(ok: 127, total: 131) == 96)  // 96.9% → 96
        #expect(ModelsUsagePresentation.successPercent(ok: 0, total: 100) == 0)
        #expect(ModelsUsagePresentation.successPercent(ok: 100, total: 100) == 100)
    }

    @Test func determinesSuccessColor() {
        #expect(ModelsUsagePresentation.successColor(79) == "orange")
        #expect(ModelsUsagePresentation.successColor(80) == "green")
        #expect(ModelsUsagePresentation.successColor(81) == "green")
        #expect(ModelsUsagePresentation.successColor(100) == "green")
        #expect(ModelsUsagePresentation.successColor(0) == "orange")
    }

    @Test func groupsOtherModels() {
        let usage = ModelsUsage(
            available: true, hours: 24,
            total: ModelsUsage.Usage(requests: 10, ok: 9, input_tokens: 100, output_tokens: 10),
            models: (0..<10).map { i in
                ModelsUsage.ModelRow(
                    platform: "test", model: "m\(i)", requests: 1, ok: 1,
                    input_tokens: 10, output_tokens: 1, avg_latency_ms: 100)
            },
            reason: nil)
        let top5 = usage.models!.prefix(5).map(\.id).toSet()
        let presentation = ModelsUsagePresentation.present(usage)
        #expect(presentation.models.count == 5)
        for model in presentation.models { #expect(top5.contains(model.id)) }
        #expect(presentation.otherCount == 5)
        #expect(presentation.isAvailable == true)
    }

    @Test func marksUnavailableWithReason() {
        let usage = ModelsUsage(available: false, hours: nil, total: nil, models: nil,
                               reason: "Host unreachable")
        let presentation = ModelsUsagePresentation.present(usage)
        #expect(presentation.isAvailable == false)
        #expect(presentation.reason == "Host unreachable")
    }

    @Test func formatsFooterWithFrenchLocale() {
        let usage = ModelsUsage(
            available: true, hours: 24,
            total: ModelsUsage.Usage(requests: 260, ok: 217, input_tokens: 4500000, output_tokens: 105000),
            models: [],
            reason: nil)
        let presentation = ModelsUsagePresentation.present(usage)
        let footer = presentation.footerText
        #expect(footer.contains("260") && footer.contains("83"))  // 217/260 = 83%
        #expect(footer.contains("4,5 M") && footer.contains("105 k"))
    }
}

private extension Collection {
    func toSet() -> Set<Element> where Element: Hashable { Set(self) }
}
