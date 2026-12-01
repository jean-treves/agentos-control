import Foundation
import Testing
@testable import AgentOSControl

struct ServerRestartTests {
    @Test func theCommandIsJTsKickstartOfTheServerAgent() {
        #expect(ServerRestart.arguments(uid: 501) == ["kickstart", "-k", "gui/501/com.jean.agentos-server"])
    }

    @Test func onlyRunningOrWaitingTasksAreNamedAsKilled() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let rows = #"""
        {"tasks":[
          {"task_id":"t1","title":"Drawback Hermès","engine":"hermes-cli","profile":"explore","status":"running"},
          {"task_id":"t2","title":"Recap","engine":"job","profile":"explore","status":"queued"},
          {"task_id":"t3","title":"Passover","engine":"hermes-cli","profile":"trusted","status":"waiting_approval"}
        ]}
        """#
        let tasks = try decoder.decode(Page.self, from: Data(rows.utf8)).tasks
        #expect(ServerRestart.live(tasks) == ["Drawback Hermès", "Passover"])
    }

    @Test func theWarningSaysWhatARestartKills() {
        #expect(ServerRestart.warning(live: []).hasPrefix("Aucun run en cours"))
        #expect(ServerRestart.warning(live: ["A"]) == "1 run en cours, tué par le redémarrage : A")
        #expect(ServerRestart.warning(live: ["A", "B", "C", "D"]).hasSuffix("A, B, C…"))
        #expect(ServerRestart.warning(live: nil).hasPrefix("État des runs inconnu"))
    }

    @Test func aFailingLaunchctlIsReportedNotSilent() {
        let said = ServerRestart.run(arguments: ["print", "gui/501/com.jean.no-such-agent-for-tests"])
        #expect(said?.hasPrefix("launchctl a échoué") == true)
    }
}

private struct Page: Decodable { let tasks: [AgentTask] }
