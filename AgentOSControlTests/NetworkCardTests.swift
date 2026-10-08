import AppKit
import Foundation
import SwiftUI
import Testing
import UserNotifications
@testable import AgentOSControl

/// A `network` approval (T8.4d, host side in another branch): approving opens the rule for this run only and the run
/// goes on; denying lets it go on without. Neither relaunches anything, so the card, the banner and the Touch ID
/// sentence say that, and not « Approuver / Refuser », which would read as a verdict on the run.
@Suite struct NetworkCardTests {
    private func approval(_ capability: String?, actionClass: String? = nil) -> Approval {
        var approval = Approval(id: "w1", ts: 1_790_000_000, capability: capability, target: "example.org:443",
                                runId: nil, timeoutAt: 1_790_000_300)
        approval.actionClass = actionClass
        return approval
    }

    @Test func theCardSaysTheRuleOpensAndTheRunContinues() {
        let wording = ApprovalOrigin.wording(for: approval("network"))
        #expect(wording.choices == [
            ApprovalOrigin.Choice(title: "Autoriser cet hôte : le run continue (Touch ID)", approves: true,
                                  prominent: true, destructive: false),
            ApprovalOrigin.Choice(title: "Refuser : le run continue sans", approves: false,
                                  prominent: false, destructive: false),  // nothing is destroyed: the run goes on
        ])
        #expect(wording.note == "La règle s'ouvre pour ce run seulement ; rien n'est relancé.")
        #expect(wording.choices.count == 2 && Set(wording.choices.map(\.approves)) == [true, false])
    }

    /// The host may class a network request as out of mandate too: there nothing stops and nothing is drafted, so the
    /// out-of-mandate wording (« Élargir le mandat : arrêter le run ») would lie about what approve does.
    @Test func aNetworkCardOutOfMandateIsStillANetworkCard() {
        let both = ApprovalOrigin.wording(for: approval("network", actionClass: "out_of_mandate"))
        #expect(both == ApprovalOrigin.wording(for: approval("network")))
        #expect(both.choices.map(\.title).allSatisfy { !$0.contains("Élargir") })
    }

    @Test func otherCardsAreExactlyWhatTheyWere() {
        let ordinary = ApprovalOrigin.wording(for: approval("terminal"))
        #expect(ordinary.choices.map(\.title) == ["Approuver (Touch ID)", "Refuser"] && ordinary.note == nil)
        let unknown = ApprovalOrigin.wording(for: approval(nil))
        #expect(unknown.choices.map(\.title) == ["Approuver (Touch ID)", "Refuser"] && unknown.note == nil)
        let out = ApprovalOrigin.wording(for: approval("terminal", actionClass: "out_of_mandate"))
        #expect(out.choices.map(\.title) == ["Refuser : le run continue sans",
                                              "Élargir le mandat : arrêter le run, nouveau brief (Touch ID)"])
        #expect(out.note == "Le brief élargi attendra ta validation dans Commandes (volet des briefs).")
        #expect(!ApprovalOrigin.isNetwork(approval("Network")) && !ApprovalOrigin.isNetwork(approval("network_x")))
    }

    /// The long labels need the stacked layout of the out-of-mandate card; an ordinary card keeps its two buttons
    /// side by side.
    @Test func longLabelsStackAndOrdinaryOnesDoNot() {
        #expect(ApprovalOrigin.wording(for: approval("network")).stacked)
        #expect(ApprovalOrigin.wording(for: approval("terminal", actionClass: "out_of_mandate")).stacked)
        #expect(!ApprovalOrigin.wording(for: approval("terminal")).stacked)
    }

    @Test func theTouchIDSentenceSaysWhatApproveDoes() {
        #expect(ApprovalOrigin.approveReason(approval("network")) == "autoriser cet hôte pour ce run : le run continue")
        #expect(ApprovalOrigin.approveReason(approval("network", actionClass: "out_of_mandate"))
                == "autoriser cet hôte pour ce run : le run continue")
        #expect(ApprovalOrigin.approveReason(approval("terminal")) == "approuver « terminal » pour AgentOS")
    }

    /// The menu bar popover shows the same cards in a fixed width: the new labels fit it, stacked, in every phase.
    @MainActor @Test func theNetworkButtonsFitTheMenuBarPopover() {
        let model = ControlModel(
            client: makeClient(recorder: RequestRecorder()), presence: .deviceOwner, notifier: nil, socket: nil)
        let room = MenuBarView.popoverWidth - 2 * 16
        for phase in [ApprovalPhase.pending, .awaitingPresence, .deciding(approve: true)] {
            let state = ApprovalState(approval: approval("network"), phase: phase)
            let row = NSHostingView(rootView: ApprovalRow(state: state, context: nil).environment(model))
            let needs = row.fittingSize.width
            #expect(needs <= room, "\(phase): the row needs \(needs) pt, the popover leaves \(room)")
        }
    }

    // MARK: Banner

    @MainActor @Test func aNetworkNotificationHasItsOwnCategory() {
        #expect(ApprovalNotifier.content(for: approval("network"), context: nil).categoryIdentifier == "NETWORK")
        #expect(ApprovalNotifier.content(for: approval("network", actionClass: "out_of_mandate"), context: nil)
            .categoryIdentifier == "NETWORK")
        #expect(ApprovalNotifier.content(for: approval("terminal", actionClass: "out_of_mandate"), context: nil)
            .categoryIdentifier == "OUT_OF_MANDATE")
        #expect(ApprovalNotifier.content(for: approval("terminal"), context: nil).categoryIdentifier == "APPROVAL")
    }

    @MainActor @Test func theNetworkBannerButtonsSayTheSameAndMeanTheSameHostDecisions() {
        let category = ApprovalNotifier.categories().first { $0.identifier == "NETWORK" }
        #expect(category?.actions.map(\.identifier) == ["NET_ALLOW", "NET_DENY"])
        #expect(category?.actions.map(\.title) == ["Autoriser : le run continue (Touch ID)", "Refuser : le run continue sans"])
        #expect(ApprovalNotifier.route("NET_ALLOW") == .approve)
        #expect(ApprovalNotifier.route("NET_DENY") == .deny)
        let identifiers = ApprovalNotifier.categories().flatMap { $0.actions.map(\.identifier) }
        #expect(identifiers.count == Set(identifiers).count)  // unique across the three categories
    }

    // MARK: Through the model

    private static let pending = #"{"pending":[{"id":"w1","ts":1790000000,"capability":"network","#
        + #""target":"example.org:443","run_id":null,"timeout_at":1790000300,"action_class":"out_of_mandate"}]}"#

    /// Deny asks no Touch ID; approve asks the network sentence; each reaches the host as the decision it carries.
    @MainActor @Test func aNetworkCardAsksTouchIDItsOwnSentenceAndSendsTheRightDecision() async {
        let reasons = ReasonRecorder()
        let recorder = RequestRecorder()
        let pending = Self.pending
        let client = HostClient(
            baseURL: URL(string: "http://127.0.0.1:3107")!, token: { "test-token" },
            transport: { request in
                await recorder.record(request)
                let body = request.httpMethod == "GET" ? pending : #"{"status":"ok"}"#
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            })
        let model = ControlModel(
            client: client, presence: HumanPresence { reason in await reasons.add(reason); return true },
            notifier: nil, socket: nil)
        await model.refreshApprovals()
        await model.decide("w1", approves: true)
        #expect(await reasons.values == ["autoriser cet hôte pour ce run : le run continue"])
        let posts = await recorder.requests.filter { $0.httpMethod == "POST" }.map { $0.url?.query() ?? "" }
        #expect(posts == ["approval_id=w1&decision=approve"])
    }
}
