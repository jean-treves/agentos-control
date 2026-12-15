import Foundation
import Testing
@testable import AgentOSControl

@Suite struct HermesTerminalTests {
    /// The app starts with launchd's bare PATH: Hermès is launched by its full path, in JT's home,
    /// with a PATH that finds the tools it calls (uv, git, brew).
    @Test func launchesHermesFromHisHomeWithAUsablePath() {
        let launch = HermesSession.launch(home: "/Users/x", environment: ["PATH": "/usr/bin", "LANG": "fr_FR.UTF-8"])
        #expect(launch.executable == "/Users/x/.local/bin/hermes")
        #expect(launch.directory == "/Users/x")
        #expect(launch.environment.contains("TERM=xterm-256color"))
        #expect(launch.environment.contains("LANG=fr_FR.UTF-8"))
        let path = launch.environment.first { $0.hasPrefix("PATH=") } ?? ""
        #expect(path.hasPrefix("PATH=/Users/x/.local/bin:/opt/homebrew/bin:"))
        #expect(path.hasSuffix(":/usr/bin"))
    }
}
