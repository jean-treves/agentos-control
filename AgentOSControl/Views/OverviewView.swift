import os
import SwiftUI

/// Aperçu: status strip, Mac maintenant (System headline + tiles polled 5 s), two cards,
/// collapsed Details, then Floor/Health below. Merged from former Aperçu and Système tabs.
struct OverviewView: View {
    @Environment(ControlModel.self) private var model
    @State private var glance: Glance?
    @State private var activity: Activity?
    @State private var activityError: String?
    private let logger = Logger(subsystem: "com.jeantreves.agentoscontrol", category: "overview")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Status strip: Host, Kill Switch, Breaker, Approvals, Job alerts
            HStack(alignment: .top, spacing: 20) {
                badge("Host", model.hostReachable == true ? "joignable" : "injoignable",
                      ok: model.hostReachable == true)
                HStack(alignment: .bottom, spacing: 8) {
                    badge("Arrêt d'urgence", model.killSwitchOn ? "ACTIF" : "inactif", ok: !model.killSwitchOn)
                    Button(model.killSwitchOn ? "Désactiver (Touch ID)" : "Déclencher (Touch ID)") {
                        Task { await model.setKillSwitch(!model.killSwitchOn) }
                    }
                    .controlSize(.small)
                }
                badge("Disjoncteur", model.breaker.map { $0.canLaunch ? "fermé" : "ouvert" } ?? "?",
                      ok: model.breaker?.canLaunch ?? true)
                badge("Approbations", "\(model.openApprovals.count) en attente", ok: model.openApprovals.isEmpty)
                if let offers = glance?.offers {
                    badge("Veille emploi", "\(offers) offres (\(glance?.jobsDate ?? "?"))", ok: true)
                }
                Spacer()
            }
            .padding()
            Divider()

            // Mac maintenant + cards + details above Floor/Health
            VSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Mac maintenant: System headline + tiles
                        if let activity, !ActivitySummary.isUnavailable(activity) {
                            VStack(alignment: .leading, spacing: 12) {
                                SystemHeadline(verdict: activity.verdict)
                                HStack(alignment: .top, spacing: 12) {
                                    ForEach(ActivitySummary.tiles(activity), id: \.title) { SystemTile(tile: $0) }
                                }
                            }
                        } else {
                            HStack {
                                Image(systemName: "cpu")
                                Text(activityError ?? ActivitySummary.unavailableMessage)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(height: 80)
                        }

                        // Two cards side by side: Models usage & Last run
                        AdaptiveGrid(minWidth: 340, spacing: 12) {
                            ModelsUsageCard()
                            LastRunCard()
                        }

                        // Collapsed details: CPU/GPU/RAM bars + facts
                        DisclosureGroup("Détails du Mac") {
                            if let activity, !ActivitySummary.isUnavailable(activity) {
                                SystemDetails(activity: activity)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .padding(16)
                }
                .background(Color(nsColor: .textBackgroundColor))

                // Floor (agents) and Health below
                FloorView().frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
                HealthView().frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
            }
        }
        .task { await pollEvery(.seconds(30)) { await loadGlance() } }
        .task { await pollEvery(.seconds(5)) { if NSApp.occlusionState.contains(.visible) { await refreshActivity() } } }
    }

    private func loadGlance() async {
        do { glance = try await model.client.glance() } catch {
            logger.notice("glance failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func refreshActivity() async {
        do {
            activity = try await model.client.activity()
            activityError = nil
        } catch {
            activity = nil
            activityError = error.localizedDescription
        }
    }

    private func badge(_ title: String, _ value: String, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Label(value, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
        }
    }
}

/// Two-column grid that wraps to one column when space is tight.
private struct AdaptiveGrid<Content: View>: View {
    let minWidth: CGFloat
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= minWidth * 2 + spacing {
                HStack(alignment: .top, spacing: spacing) {
                    content().frame(maxWidth: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: spacing) {
                    content()
                }
            }
        }
        .frame(height: 200)
    }
}

/// Reusable system details: bars and facts from SystemView.
private struct SystemDetails: View {
    let activity: Activity

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SystemFacts(facts: ActivitySummary.facts(activity))
            VStack(alignment: .leading, spacing: 8) {
                Text("Plus gourmandes").font(.headline)
                HStack(alignment: .top, spacing: 16) {
                    SystemBars(title: "CPU", bars: ActivitySummary.bars(activity.topCpu, unit: .percent))
                    SystemBars(title: "GPU", bars: ActivitySummary.bars(activity.topGpu, unit: .percent))
                    SystemBars(title: "RAM", bars: ActivitySummary.bars(activity.topRam, unit: .gigabytes))
                }
            }
        }
    }
}
