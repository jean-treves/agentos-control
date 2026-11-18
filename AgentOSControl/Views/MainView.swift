import AppKit
import SwiftUI

/// The AgentOS window (spec §16.3): a sidebar of sections; each screen polls only while shown.
struct MainView: View {
    @Environment(ControlModel.self) private var model
    /// nil (tests, previews): the native sections only.
    @Environment(WebShell.self) private var shell: WebShell?
    @SceneStorage("section") private var section: SidebarItem = .overview
    @State private var showsPitch = false

    var body: some View {
        NavigationSplitView {
            // id: \.self, not the Identifiable id: the rows must be tagged with the SidebarItem itself, or
            // a click stores a String tag the SidebarItem? binding cannot take and nothing gets selected.
            List(selection: selection) {
                ForEach(SidebarGroup.allCases, id: \.self) { group in
                    Section(group.title) {
                        ForEach(group.items, id: \.self) { item in
                            Label(item.title, systemImage: item.symbol)
                                .badge(item == .approvals ? model.openApprovals.count : 0)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            detail(section).navigationTitle(section.title)
        }
        .frame(minWidth: 900, minHeight: 560)
        .sheet(isPresented: $showsPitch) { PitchView() }
        .onChange(of: model.requestedSection, initial: true) { _, item in
            guard let item else { return }
            // agentos://section/journal/graphes: the web view opens on that page of the section.
            if let route = model.requestedRoute { shell?.pendingRoute = route }
            let unchanged = section == item
            section = item
            model.clearSectionRequest()
            if unchanged, let shell, shell.showsWeb(item), let id = WebSection.ids[item] { shell.show(id) }
        }
        .task {
            shell?.onSelect = { section = $0 }
            shell?.onPitch = { showsPitch = true }
            await shell?.probe()
        }
        // The host came back: it may now serve the web UI (or have lost it).
        .onChange(of: model.hostReachable) { _, reachable in
            if reachable == true { Task { await shell?.probe() } }
        }
        // A click on an approval's notification asks for its card. `initial`: with the window closed, the
        // request is set before this view exists, so no change would ever be seen.
        // Deferred by an open sheet, the request does not expire: a window opened later honours it once.
        .onChange(of: model.revealedApprovalID, initial: true) { _, id in
            if Self.shouldSwitchSection(revealed: id, windows: NSApp.windows) { section = .approvals }
        }
    }

    /// A click on an approval's notification switches to Approbations, except while a sheet is open: leaving the
    /// section removes the view that presents it, and the sheet with what JT typed (a Drawback prompt, a review).
    /// The request stays pending; ApprovalsView takes it when JT opens the section himself.
    static func shouldSwitchSection(revealed: String?, windows: [NSWindow]) -> Bool {
        revealed != nil && !windows.contains { $0.attachedSheet != nil }
    }

    private var selection: Binding<SidebarItem?> {
        Binding(get: { section }, set: { if let item = $0 { section = item } })
    }

    /// Web sections share one branch, so switching between two of them only updates the web view.
    @ViewBuilder private func detail(_ item: SidebarItem) -> some View {
        if let shell, shell.showsWeb(item), let id = WebSection.ids[item] {
            WebSectionView(shell: shell, section: id)
        } else {
            native(item)
        }
    }

    /// The SwiftUI screens: always for the native sections, and the fallback when the web UI is out of reach.
    @ViewBuilder private func native(_ item: SidebarItem) -> some View {
        switch item {
        case .overview: OverviewView()
        case .system: SystemView()
        case .learn, .journal, .veille:
            // Web only: no SwiftUI screen behind them.
            ContentUnavailableView("\(item.title) indisponible", systemImage: item.symbol,
                                   description: Text("Le host ne sert pas l'interface web (/ui/)."))
        case .conversation: ConversationView()
        case .commands: CommandsView()
        case .briefs: BriefsSectionView()
        case .results: ResultsView()
        case .approvals: ApprovalsView()
        case .runs: RunsView()
        case .direct: DirectView()
        case .diffs: DiffsView()
        case .commits: CommitsView()
        case .modifs: ModifsView()
        case .tasks: TasksView()
        case .memory: MemoryView()
        case .storage: StorageView()
        case .jobs: JobsView()
        case .wiki: WikiView()
        }
    }
}

/// The sidebar's headers, in display order.
enum SidebarGroup: CaseIterable {
    case pilotage, code, savoir

    var title: String {
        switch self {
        case .pilotage: "Pilotage"
        case .code: "Code"
        case .savoir: "Savoir"
        }
    }

    /// In `SidebarItem.allCases` order.
    var items: [SidebarItem] { SidebarItem.allCases.filter { $0.group == self } }
}

/// Sidebar sections, in display order (grouped under `SidebarGroup`).
enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case overview, system, commands, briefs, results, approvals, runs, tasks
    case direct, diffs, commits, modifs
    case learn, conversation, memory, journal, veille, storage, jobs, wiki

    var id: String { rawValue }

    var group: SidebarGroup {
        switch self {
        case .overview, .system, .commands, .briefs, .results, .approvals, .runs, .tasks: .pilotage
        case .direct, .diffs, .commits, .modifs: .code
        case .learn, .conversation, .memory, .journal, .veille, .storage, .jobs, .wiki: .savoir
        }
    }

    var title: String {
        switch self {
        case .overview: "Aperçu"
        case .system: "Système"
        case .learn: "Apprendre"
        case .conversation: "Conversation"
        case .commands: "Commandes"
        case .briefs: "Briefs"
        case .results: "Résultats"
        case .approvals: "Approbations"
        case .runs: "Runs"
        case .direct: "Direct"
        case .diffs: "Diffs"
        case .commits: "Commits"
        case .modifs: "Modifs"
        case .tasks: "Tâches"
        case .memory: "Mémoire"
        case .journal: "Journal"
        case .veille: "Veille"
        case .storage: "Stockage"
        case .jobs: "Veille emploi"
        case .wiki: "Wiki"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.33percent"
        case .system: "cpu"
        case .learn: "graduationcap"
        case .conversation: "bubble.left.and.bubble.right"
        case .commands: "bolt"
        case .briefs: "doc.badge.gearshape"
        case .results: "doc.text.magnifyingglass"
        case .approvals: "hand.raised"
        case .runs: "list.bullet.rectangle"
        case .direct: "waveform.path.ecg"
        case .diffs: "plusminus"
        case .commits: "arrow.triangle.branch"
        case .modifs: "pencil.line"
        case .tasks: "checklist"
        case .memory: "brain"
        case .journal: "newspaper"
        case .veille: "binoculars"
        case .storage: "internaldrive"
        case .jobs: "briefcase"
        case .wiki: "book.closed"
        }
    }
}

/// Runs `work` now, then every `interval`, until the calling `.task` is cancelled: screens poll
/// only while they are on screen.
func pollEvery(_ interval: Duration, _ work: () async -> Void) async {
    while !Task.isCancelled {
        await work()
        try? await Task.sleep(for: interval)
    }
}
