import Foundation
import Testing
@testable import AgentOSControl

/// The « Système » section: thresholds, availability, facts and bars of `GET /api/activity`.
@Suite struct ActivityTests {
    private func decode(_ json: String) throws -> Activity {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Activity.self, from: Data(json.utf8))
    }

    @Test func thresholdsAre60And85() {
        #expect(ActivitySummary.level(0) == .normal && ActivitySummary.level(59.9) == .normal)
        #expect(ActivitySummary.level(60) == .warning && ActivitySummary.level(85) == .warning)
        #expect(ActivitySummary.level(85.1) == .critical && ActivitySummary.level(100) == .critical)
    }

    @Test func unavailableWhenHiddenOrOlderThan30Seconds() throws {
        #expect(ActivitySummary.isUnavailable(try decode(#"{"available":false,"age_s":1}"#)))
        #expect(ActivitySummary.isUnavailable(try decode(#"{"available":true,"age_s":30.1}"#)))
        #expect(!ActivitySummary.isUnavailable(try decode(#"{"available":true,"age_s":30}"#)))
        #expect(!ActivitySummary.isUnavailable(try decode(Fixture.activity)))
        #expect(ActivitySummary.isUnavailable(try decode("{}")))
    }

    @Test func tilesCarryTheValueTheLevelAndTheClampedHistory() throws {
        let tiles = ActivitySummary.tiles(try decode(Fixture.activity))
        #expect(tiles.map(\.title) == ["CPU", "GPU", "Mémoire"])
        #expect(tiles[0].valueText == "33\u{00A0}%" && tiles[0].level == .normal && tiles[0].series == [30, 33, 35])
        #expect(tiles[1].valueText == "51\u{00A0}%" && tiles[1].level == .normal)
        #expect(tiles[0].accessibilityLabel == "CPU : 33\u{00A0}%, normal")
    }

    @Test func memoryShowsTheUsedShareButIsColouredByPressure() throws {
        let memory = ActivitySummary.tiles(try decode(Fixture.activity))[2]
        #expect(memory.valueText == "71\u{00A0}%")  // 11.4 / 16.0
        #expect(memory.level == .normal)  // pressure 47, not 71 used
        #expect(memory.detail == "11,4 / 16,0\u{00A0}Go · pression 47\u{00A0}%")
        let pressed = try decode(#"{"mem_used_gb":15,"mem_total_gb":16,"mem_pressure_pct":90}"#)
        #expect(ActivitySummary.tiles(pressed)[2].level == .critical)
        let noPressure = try decode(#"{"mem_used_gb":15,"mem_total_gb":16}"#)
        #expect(ActivitySummary.tiles(noPressure)[2].level == nil)
    }

    @Test func historyIsClampedTo0To100AndCappedAt360Points() throws {
        let long = (0..<400).map { "\($0)" }.joined(separator: ",")
        let activity = try decode(#"{"history":{"cpu":[-5,120,50],"gpu":[],"mem":[\#(long)]}}"#)
        let tiles = ActivitySummary.tiles(activity)
        #expect(tiles[0].series == [0, 100, 50])
        #expect(tiles[2].series.count == 360 && tiles[2].series.first == 40 && tiles[2].series.last == 100)
        #expect(tiles[1].series.isEmpty && tiles[1].valueText == "—" && tiles[1].level == nil)
    }

    @Test func aTileFallsBackToTheLastHistoryPoint() throws {
        let tile = ActivitySummary.tiles(try decode(#"{"history":{"cpu":[10,90]}}"#))[0]
        #expect(tile.valueText == "90\u{00A0}%" && tile.level == .critical)
    }

    @Test func factsOmitWhatIsMissing() throws {
        let facts = ActivitySummary.facts(try decode(Fixture.activity))
        #expect(facts.map(\.label) == ["Charge", "Cœurs", "Swap", "Disque libre", "Température", "Batterie"])
        #expect(facts.map(\.value) == ["6,15", "8", "0,3\u{00A0}Go", "65,2\u{00A0}Go", "59\u{00A0}°C", "49\u{00A0}%"])
        let partial = ActivitySummary.facts(try decode(#"{"cores":10,"temp_c":null}"#))
        #expect(partial == [ActivitySummary.Fact(label: "Cœurs", value: "10")])
        #expect(ActivitySummary.facts(try decode("{}")).isEmpty)
    }

    @Test func barsAreLargestFirstCappedAt8AndScaledToTheColumnMax() {
        let items = (1...12).map { Activity.Ranked(name: "app\($0)", value: Double($0)) }
            + [Activity.Ranked(name: "", value: 99), Activity.Ranked(name: "neg", value: -1)]
        let bars = ActivitySummary.bars(items, unit: .percent)
        #expect(bars.count == 8 && bars.first?.name == "app12" && bars.last?.name == "app5")
        #expect(bars.first?.fraction == 1 && bars.last?.fraction == 5.0 / 12.0)
        let ram = ActivitySummary.bars([Activity.Ranked(name: "Pages web", value: 2.2)], unit: .gigabytes)
        #expect(ram == [ActivitySummary.Bar(name: "Pages web", value: "2,2\u{00A0}Go", fraction: 1)])
        #expect(ActivitySummary.bars([], unit: .percent).isEmpty)
        #expect(ActivitySummary.bars([Activity.Ranked(name: "idle", value: 0)], unit: .percent).first?.fraction == 0)
    }

    @Test func headlineAndToneFollowTheVerdict() throws {
        let verdict = try decode(Fixture.activity).verdict
        #expect(ActivitySummary.headline(verdict) == "Santé du Mac : Satisfaisant")
        #expect(ActivitySummary.headline(nil) == "Santé du Mac : inconnue")
        #expect(ActivitySummary.VerdictTone(level: "good") == .good && ActivitySummary.VerdictTone(level: "warn") == .warning)
        #expect(ActivitySummary.VerdictTone(level: "bad") == .bad && ActivitySummary.VerdictTone(level: "?") == .unknown)
    }

    @Test func formattingIsFrenchWhateverTheMacsRegion() {
        #expect(ActivitySummary.decimal(1234.5) == "1\u{202F}234,5")
        #expect(ActivitySummary.percent(53.6) == "54\u{00A0}%")
        #expect(ActivitySummary.percent(1e30) == "1000000000\u{00A0}%")  // clamped, never a trap
    }
}
