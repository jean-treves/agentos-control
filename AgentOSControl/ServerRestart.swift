import Foundation

/// Restart of the AgentOS host from the app (JT, 2026-12-01): `launchctl kickstart -k` of its LaunchAgent,
/// the same command JT typed in Terminal. A run launched from the app belongs to the server's process, so a
/// restart kills it (`owner_lost`, 2026-10-05): the live ones are named before JT confirms.
nonisolated enum ServerRestart {
    static let label = "com.jean.agentos-server"
    /// Statuses whose run a restart would kill.
    static let liveStatuses: Set<String> = ["running", "waiting_approval"]

    static func arguments(uid: uid_t = getuid()) -> [String] {
        ["kickstart", "-k", "gui/\(uid)/\(label)"]
    }

    /// Titles of the tasks a restart would kill.
    static func live(_ tasks: [AgentTask]) -> [String] {
        tasks.filter { liveStatuses.contains($0.status) }.map(\.title)
    }

    /// The confirmation's text. `live == nil`: the task list could not be read (the server may be down).
    static func warning(live: [String]?) -> String {
        guard let live else {
            return "État des runs inconnu (serveur injoignable ?) : un run en cours serait tué."
        }
        if live.isEmpty { return "Aucun run en cours : le serveur redémarre en quelques secondes." }
        let names = live.prefix(3).joined(separator: ", ") + (live.count > 3 ? "…" : "")
        return "\(live.count) run\(live.count > 1 ? "s" : "") en cours, tué\(live.count > 1 ? "s" : "") "
            + "par le redémarrage : \(names)"
    }

    /// nil when launchctl exited 0, else what it said.
    static func run(arguments: [String] = ServerRestart.arguments()) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        do { try process.run() } catch { return "launchctl introuvable : \(error.localizedDescription)" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return nil }
        let said = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return "launchctl a échoué (code \(process.terminationStatus))" + (said.isEmpty ? "" : " : \(said)")
    }
}
