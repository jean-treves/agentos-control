import Foundation
import Testing
@testable import AgentOSControl

/// JT, 2026-12-16 (run 08d905dd, MiniMax wanting `git init` in /tmp): the card said « Hors mandat : hors du worktree :
/// /tmp » and nothing about why it matters or what to click. Each host reason now carries a plain explanation.
@Suite struct ApprovalExplanationTests {
    private func outOfMandate(_ reason: String?) -> Approval {
        var approval = Approval(id: "o1", ts: 1_790_000_000, capability: "terminal",
                                target: "cd /tmp && git init", runId: nil, timeoutAt: 1_790_000_300)
        approval.actionClass = "out_of_mandate"
        approval.reason = reason
        return approval
    }

    @Test func aPathOutsideTheWorktreeIsExplainedWithThePathAndTheAdvice() throws {
        let text = try #require(ApprovalOrigin.explanation(outOfMandate("hors du worktree : /tmp")))
        #expect(text.contains("/tmp"))
        #expect(text.contains("tmp_path"))
        #expect(text.contains("Refuser"))
    }

    @Test func everyHostReasonHasItsOwnExplanation() {
        let reasons = ["push", "secrets", "réseau", "hors du worktree : /tmp",
                       "hors du worktree : chemin illisible ('$X')", "chemin qui remonte hors du worktree (..)",
                       "cd vers le dossier personnel ou un chemin que le texte ne donne pas",
                       "ambigu : le texte ne dit pas où la commande agit (variable, substitution, échappement)"]
        let texts = reasons.map { ApprovalOrigin.explanation(outOfMandate($0)) }
        #expect(texts.allSatisfy { $0 != nil })
        #expect(Set(texts.compactMap { $0 }).count == reasons.count)
    }

    @Test func anUnknownReasonStillSaysWhatRefusingDoes() throws {
        let text = try #require(ApprovalOrigin.explanation(outOfMandate("quelque chose de nouveau")))
        #expect(text.contains("le run continue sans"))
    }

    @Test func anOrdinaryApprovalHasNoExplanation() {
        let approval = Approval(id: "n1", ts: 1_790_000_000, capability: "terminal", target: "ls",
                                runId: nil, timeoutAt: 1_790_000_300)
        #expect(ApprovalOrigin.explanation(approval) == nil)
    }
}
