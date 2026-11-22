import Foundation

/// Presentation logic for models usage dashboard card.
enum ModelsUsagePresentation {
    struct ModelPresentation: Identifiable {
        let id: String
        let shortName: String
        let platform: String
        let requests: Int
        let successPercent: Int
        let successColor: String
    }

    struct Presentation {
        let isAvailable: Bool
        let models: [ModelPresentation]
        let otherCount: Int
        let totalRequests: Int
        let totalSuccessPercent: Int
        let footerText: String
        let reason: String?
    }

    /// Format a number with French thousands separator (space) and decimal separator (comma).
    static func formatted(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = " "
        formatter.usesGroupingSeparator = true
        formatter.locale = Locale(identifier: "fr_FR")
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Format large numbers with k (thousands) or M (millions), French decimal separator (comma).
    static func compactFormatted(_ value: Int) -> String {
        let abs = abs(value)
        if abs >= 1_000_000 {
            let millions = Double(value) / 1_000_000
            let formatter = NumberFormatter()
            formatter.minimumFractionDigits = 1
            formatter.maximumFractionDigits = 1
            formatter.decimalSeparator = ","
            formatter.locale = Locale(identifier: "fr_FR")
            let str = formatter.string(from: NSNumber(value: millions)) ?? "\(millions)"
            return "\(str) M"
        } else if abs >= 1_000 {
            let thousands = Double(value) / 1_000
            let formatter = NumberFormatter()
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 0
            formatter.locale = Locale(identifier: "fr_FR")
            let str = formatter.string(from: NSNumber(value: thousands)) ?? "\(thousands)"
            return "\(str) k"
        } else {
            return formatted(value)
        }
    }

    /// Extract short model name: "nvidia/poolside/laguna" → "laguna" (after the last /).
    static func shortName(_ fullName: String) -> String {
        fullName.split(separator: "/").last.map(String.init) ?? fullName
    }

    /// Calculate success percentage from ok and total requests.
    static func successPercent(ok: Int, total: Int) -> Int {
        guard total > 0 else { return 0 }
        return Int(Double(ok) / Double(total) * 100)
    }

    /// Return color name for success percentage: orange if below 80%, green otherwise.
    static func successColor(_ percent: Int) -> String {
        percent >= 80 ? "green" : "orange"
    }

    /// Convert raw ModelsUsage to presentation format: top 5 models with aggregated "Others".
    static func present(_ usage: ModelsUsage) -> Presentation {
        guard usage.available, let total = usage.total, let models = usage.models else {
            return Presentation(
                isAvailable: false,
                models: [],
                otherCount: 0,
                totalRequests: 0,
                totalSuccessPercent: 0,
                footerText: "",
                reason: usage.reason
            )
        }

        let top5 = Array(models.prefix(5)).map { model in
            ModelPresentation(
                id: "\(model.platform)/\(model.model)",
                shortName: shortName(model.model),
                platform: model.platform,
                requests: model.requests,
                successPercent: successPercent(ok: model.ok, total: model.requests),
                successColor: successColor(successPercent(ok: model.ok, total: model.requests))
            )
        }

        let otherCount = max(0, models.count - 5)
        let otherRequests = models.dropFirst(5).reduce(0) { $0 + $1.requests }
        let totalSuccessPercent = successPercent(ok: total.ok, total: total.requests)

        let footerText = """
        \(formatted(total.requests)) requêtes · \(totalSuccessPercent) % réussies · \
        \(compactFormatted(total.input_tokens)) jetons en entrée · \(compactFormatted(total.output_tokens)) en sortie
        """
        if otherCount > 0 {
            let footer = """
            \(footerText)
            Autres : \(formatted(otherRequests)) requêtes
            """
            return Presentation(
                isAvailable: true,
                models: top5,
                otherCount: otherCount,
                totalRequests: total.requests,
                totalSuccessPercent: totalSuccessPercent,
                footerText: footer,
                reason: nil
            )
        }

        return Presentation(
            isAvailable: true,
            models: top5,
            otherCount: 0,
            totalRequests: total.requests,
            totalSuccessPercent: totalSuccessPercent,
            footerText: footerText,
            reason: nil
        )
    }
}
