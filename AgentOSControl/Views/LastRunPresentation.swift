import Foundation

/// Presentation logic for the last run card.
enum LastRunPresentation {
    enum Color: String {
        case green, orange, red, gray
    }

    struct PillStyle {
        let label: String
        let color: Color
    }

    /// Map run status to pill style.
    static func pillStyle(for status: String?) -> PillStyle {
        switch status {
        case "completed": PillStyle(label: "terminé", color: .green)
        case "killed": PillStyle(label: "tué", color: .orange)
        case "failed": PillStyle(label: "échoué", color: .red)
        default: PillStyle(label: status ?? "?", color: .gray)
        }
    }

    /// Format relative time in French from ended_at ISO timestamp and a reference now.
    static func relativeTime(from isoString: String?, now: Date = .now) -> String? {
        guard let isoString else { return nil }
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: isoString) else { return nil }
        let interval = now.timeIntervalSince(date)
        if interval < 60 {
            return "il y a quelques secondes"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "il y a \(minutes) min"
        } else if interval < 86400 {
            let hours = Int(interval / 3600)
            return "il y a \(hours) h"
        } else {
            let days = Int(interval / 86400)
            return "il y a \(days) j"
        }
    }

}
