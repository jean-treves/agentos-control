import Foundation

/// `GET /api/activity`: what the desktop widget measures about this Mac. Every field may be missing (the widget
/// samples a sensor at a time), so each decodes to nil or empty and nothing throws.
nonisolated struct Activity: Decodable, Sendable, Equatable {
    /// `available` false or `ageS` over `ActivitySummary.maxAge`: the widget is hidden or asleep, the numbers are stale.
    let available: Bool
    let ageS: Double?
    let cpuPct: Double?
    let gpuPct: Double?
    let load1: Double?
    let cores: Double?
    let memUsedGb: Double?
    let memTotalGb: Double?
    let memPressurePct: Double?
    let swapGb: Double?
    let diskFreeGb: Double?
    let tempC: Double?
    let batteryPct: Double?
    let verdict: Verdict?
    /// Values are percentages.
    let topCpu: [Ranked]
    let topGpu: [Ranked]
    /// Values are Go.
    let topRam: [Ranked]
    let history: History?

    nonisolated struct Verdict: Decodable, Sendable, Equatable {
        /// good | warn | bad; anything else is shown without a colour.
        let level: String
        let label: String
        let reasons: [String]

        private enum CodingKeys: String, CodingKey { case level, label, reasons }

        init(level: String = "", label: String = "", reasons: [String] = []) {
            self.level = level
            self.label = label
            self.reasons = reasons
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            level = container.lenient(String.self, .level) ?? ""
            label = container.lenient(String.self, .label) ?? ""
            reasons = container.lenient([String].self, .reasons) ?? []
        }
    }

    nonisolated struct Ranked: Decodable, Sendable, Equatable {
        let name: String
        let value: Double

        private enum CodingKeys: String, CodingKey { case name, value }

        init(name: String, value: Double) {
            self.name = name
            self.value = value
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = container.lenient(String.self, .name) ?? ""
            value = container.lenient(Double.self, .value) ?? 0
        }
    }

    /// Percentages, oldest first, one point every `stepS` seconds (up to 360 of them).
    nonisolated struct History: Decodable, Sendable, Equatable {
        let stepS: Double?
        let cpu: [Double]
        let gpu: [Double]
        let mem: [Double]

        private enum CodingKeys: String, CodingKey { case stepS, cpu, gpu, mem }

        init(stepS: Double? = nil, cpu: [Double] = [], gpu: [Double] = [], mem: [Double] = []) {
            self.stepS = stepS
            self.cpu = cpu
            self.gpu = gpu
            self.mem = mem
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            stepS = container.lenient(Double.self, .stepS)
            cpu = container.lenient([Double].self, .cpu) ?? []
            gpu = container.lenient([Double].self, .gpu) ?? []
            mem = container.lenient([Double].self, .mem) ?? []
        }
    }

    private enum CodingKeys: String, CodingKey {
        case available, ageS, cpuPct, gpuPct, load1, cores, memUsedGb, memTotalGb, memPressurePct, swapGb
        case diskFreeGb, tempC, batteryPct, verdict, topCpu, topGpu, topRam, history
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        available = container.lenient(Bool.self, .available) ?? false
        ageS = container.lenient(Double.self, .ageS)
        cpuPct = container.lenient(Double.self, .cpuPct)
        gpuPct = container.lenient(Double.self, .gpuPct)
        load1 = container.lenient(Double.self, .load1)
        cores = container.lenient(Double.self, .cores)
        memUsedGb = container.lenient(Double.self, .memUsedGb)
        memTotalGb = container.lenient(Double.self, .memTotalGb)
        memPressurePct = container.lenient(Double.self, .memPressurePct)
        swapGb = container.lenient(Double.self, .swapGb)
        diskFreeGb = container.lenient(Double.self, .diskFreeGb)
        tempC = container.lenient(Double.self, .tempC)
        batteryPct = container.lenient(Double.self, .batteryPct)
        verdict = container.lenient(Verdict.self, .verdict)
        topCpu = container.lenient([Ranked].self, .topCpu) ?? []
        topGpu = container.lenient([Ranked].self, .topGpu) ?? []
        topRam = container.lenient([Ranked].self, .topRam) ?? []
        history = container.lenient(History.self, .history)
    }
}

/// Thresholds and wording of the Système section. Pure: the view draws, this decides.
nonisolated enum ActivitySummary {
    /// Older than this, the widget that writes the data is hidden or asleep.
    static let maxAge: Double = 30
    static let maxHistoryPoints = 360
    static let maxBarsPerColumn = 8
    static let warningFrom: Double = 60
    static let criticalAbove: Double = 85

    nonisolated enum Level: Equatable, Sendable {
        case normal, warning, critical

        /// Never colour alone: the view shows this word and `symbol` beside the colour.
        var label: String {
            switch self {
            case .normal: "Normal"
            case .warning: "Élevé"
            case .critical: "Critique"
            }
        }

        var symbol: String {
            switch self {
            case .normal: "checkmark.circle"
            case .warning: "exclamationmark.triangle"
            case .critical: "exclamationmark.octagon"
            }
        }
    }

    /// < 60 normal, 60 to 85 included warning, above 85 critical.
    static func level(_ percent: Double) -> Level {
        if percent > criticalAbove { return .critical }
        return percent >= warningFrom ? .warning : .normal
    }

    static func isUnavailable(_ activity: Activity) -> Bool {
        !activity.available || (activity.ageS ?? 0) > maxAge
    }

    static let unavailableMessage = "Données indisponibles : le widget de bureau est masqué ou en veille."

    // MARK: Tiles

    /// A tile's current value, its level, and the history it draws (clamped to 0...100, newest 360 points).
    nonisolated struct Tile: Equatable, Sendable {
        let title: String
        let percent: Double?
        let level: Level?
        let detail: String
        let series: [Double]

        var valueText: String { percent.map(ActivitySummary.percent) ?? "—" }

        /// What a screen reader says for the chart: the title, the current value and its level.
        var accessibilityLabel: String {
            guard let level else { return "\(title) : valeur indisponible" }
            return "\(title) : \(valueText), \(level.label.lowercased())"
        }
    }

    static func tiles(_ activity: Activity) -> [Tile] {
        let history = activity.history ?? Activity.History()
        let cpu = activity.cpuPct ?? history.cpu.last
        let gpu = activity.gpuPct ?? history.gpu.last
        let memPercent = memoryPercent(activity)
        return [
            tile("CPU", percent: cpu, level: cpu.map(level), detail: loadDetail(activity), series: history.cpu),
            tile("GPU", percent: gpu, level: gpu.map(level), detail: "", series: history.gpu),
            // Memory is coloured by pressure (what the OS feels), not by the share used, which macOS keeps high; no pressure, no colour.
            tile("Mémoire", percent: memPercent ?? history.mem.last, level: activity.memPressurePct.map(level),
                 detail: memoryDetail(activity), series: history.mem),
        ]
    }

    private static func tile(_ title: String, percent: Double?, level: Level?, detail: String, series: [Double]) -> Tile {
        Tile(title: title, percent: percent, level: level, detail: detail,
             series: Array(series.suffix(maxHistoryPoints)).map { min(max($0, 0), 100) })
    }

    static func memoryPercent(_ activity: Activity) -> Double? {
        guard let used = activity.memUsedGb, let total = activity.memTotalGb, total > 0 else { return nil }
        return used / total * 100
    }

    private static func loadDetail(_ activity: Activity) -> String {
        guard let load = activity.load1 else { return "" }
        return "charge \(decimal(load, digits: 2))"
    }

    private static func memoryDetail(_ activity: Activity) -> String {
        var parts: [String] = []
        if let used = activity.memUsedGb, let total = activity.memTotalGb {
            parts.append("\(decimal(used)) / \(gb(total))")
        }
        if let pressure = activity.memPressurePct { parts.append("pression \(percent(pressure))") }
        return parts.joined(separator: " · ")
    }

    // MARK: Facts

    nonisolated struct Fact: Equatable, Sendable {
        let label: String
        let value: String
    }

    /// The small facts under the tiles; a missing value leaves its fact out.
    static func facts(_ activity: Activity) -> [Fact] {
        let candidates: [(String, String?)] = [
            ("Charge", activity.load1.map { decimal($0, digits: 2) }),
            ("Cœurs", activity.cores.map { "\(whole($0))" }),
            ("Swap", activity.swapGb.map(gb)),
            ("Disque libre", activity.diskFreeGb.map(gb)),
            ("Température", activity.tempC.map { "\(whole($0))\u{00A0}°C" }),
            ("Batterie", activity.batteryPct.map(percent)),
        ]
        return candidates.compactMap { label, value in value.map { Fact(label: label, value: $0) } }
    }

    // MARK: Heaviest apps

    nonisolated struct Bar: Equatable, Sendable {
        let name: String
        let value: String
        /// 0...1 against the column's largest value.
        let fraction: Double
    }

    nonisolated enum Unit: Sendable { case percent, gigabytes }

    /// Up to 8 apps, largest first, nameless rows dropped.
    static func bars(_ items: [Activity.Ranked], unit: Unit) -> [Bar] {
        let kept = items.filter { !$0.name.isEmpty && $0.value.isFinite && $0.value >= 0 }
            .sorted { $0.value > $1.value }.prefix(maxBarsPerColumn)
        let top = kept.first?.value ?? 0
        return kept.map { item in
            Bar(name: item.name, value: unit == .percent ? percent(item.value) : gb(item.value),
                fraction: top > 0 ? item.value / top : 0)
        }
    }

    // MARK: Verdict

    nonisolated enum VerdictTone: Equatable, Sendable {
        case good, warning, bad, unknown

        init(level: String) {
            switch level {
            case "good": self = .good
            case "warn": self = .warning
            case "bad": self = .bad
            default: self = .unknown
            }
        }

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .bad: "exclamationmark.octagon.fill"
            case .unknown: "questionmark.circle"
            }
        }
    }

    /// « Santé du Mac : Satisfaisant »; « Santé du Mac : inconnue » without a label.
    static func headline(_ verdict: Activity.Verdict?) -> String {
        let label = verdict?.label ?? ""
        return "Santé du Mac : \(label.isEmpty ? "inconnue" : label)"
    }

    // MARK: Formatting (French, fixed locale: the UI is French whatever the Mac's region)

    private static let locale = Locale(identifier: "fr_FR")

    static func decimal(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    /// Rounded to an Int without trapping on a wild value.
    private static func whole(_ value: Double) -> Int { Int(min(max(value.rounded(), -1e9), 1e9)) }

    /// `54 %` with a no-break space.
    static func percent(_ value: Double) -> String { "\(whole(value))\u{00A0}%" }

    /// `11,4 Go`.
    static func gb(_ value: Double) -> String { "\(decimal(value))\u{00A0}Go" }
}
