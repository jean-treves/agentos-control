import AppKit
import SwiftUI

/// The AgentOS window (spec §16.3): a sidebar of sections; each screen polls only while shown.
struct MainView: View {
    @Environment(ControlModel.self) private var model
    /// nil (tests, previews): the native sections only.
    @Environment(WebShell.self) private var shell: WebShell?
    @SceneStorage("section") private var section: SidebarItem = .overview
    /// The tab each hub last showed (`HubPages.raw`).
    @SceneStorage("hubPages") private var hubPages = ""
    /// Bumped by Rafraîchir: a native screen rebuilt from scratch runs its `.task` again.
    @State private var reloads = 0

    var body: some View {
        NavigationSplitView {
            // id: \.self: the rows must be tagged with the SidebarHub itself, or a click stores a tag the
            // SidebarHub? binding cannot take and nothing gets selected.
            List(selection: selection) {
                ForEach(SidebarGroup.allCases, id: \.self) { group in
                    Section(group.title) {
                        ForEach(group.items, id: \.self) { hub in
                            HStack {
                                Label(hub.title, systemImage: hub.symbol)
                                    .badge(hub == .commands ? model.openApprovals.count : hub == .prs ? model.pullRequests.count : 0)
                                if hub == .overview, model.unseenBriefsCount > 0 {
                                    Spacer()
                                    NewBriefsBadge(count: model.unseenBriefsCount)
                                }
                            }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) { RestartServerButton() }
        } detail: {
            detail(section)
                .navigationTitle(section.hub?.title ?? section.title)
                .toolbar {
                    if let hub = section.hub, hub.pages.count > 1 {
                        ToolbarItem(placement: .principal) {
                            Picker("Onglet", selection: $section) {
                                ForEach(hub.pages, id: \.self) { Text($0.tabTitle).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        // A segmented picker cannot colour one segment: the count sits right after it.
                        if hub == .overview, model.unseenBriefsCount > 0 {
                            ToolbarItem(placement: .principal) {
                                Button { section = .briefs } label: {
                                    NewBriefsBadge(count: model.unseenBriefsCount)
                                }
                                .buttonStyle(.plain)
                                .help("Ouvrir Briefs")
                            }
                        }
                    }
                    if section.hub?.group == .savoir {
                        ToolbarItem(placement: .primaryAction) {
                            Button(action: refresh) { Label("Rafraîchir", systemImage: "arrow.clockwise") }
                                .keyboardShortcut("r")
                                .help("Rafraîchir (⌘R)")
                        }
                    }
                }
        }
        .frame(minWidth: 900, minHeight: 560)
        .onChange(of: section, initial: true) { _, page in
            // A stored « conversation » (before 2026-11-22) has no hub: Aperçu instead.
            if Self.visible(page) != page { section = Self.visible(page); return }
            hubPages = HubPages(hubPages).remembering(page).raw
            if page == .briefs { model.markBriefsSeen() }
        }
        // A brief that arrives while Briefs is on screen is seen at once.
        .onChange(of: model.briefs) { _, _ in
            if section == .briefs { model.markBriefsSeen() }
        }
        .onChange(of: model.requestedSection, initial: true) { _, requested in
            guard let requested else { return }
            let item = Self.visible(requested)
            // agentos://section/journal/graphes: the web view opens on that page of the section.
            if let route = model.requestedRoute { shell?.pendingRoute = route }
            let unchanged = section == item
            section = item
            model.clearSectionRequest()
            if unchanged, let shell, shell.showsWeb(item), let id = WebSection.ids[item] { shell.show(id) }
        }
        .task {
            shell?.onSelect = { section = $0 }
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

    /// The section itself, or Aperçu for one the sidebar no longer shows (Conversation).
    static func visible(_ item: SidebarItem) -> SidebarItem { item.hub == nil ? .overview : item }

    /// The highlighted hub is the current section's; a click on another opens the tab it last showed.
    private var selection: Binding<SidebarHub?> {
        Binding(get: { section.hub }, set: { hub in
            if let hub, hub != section.hub { section = HubPages(hubPages).page(for: hub) }
        })
    }

    /// Web sections share one branch, so switching between two of them only updates the web view.
    @ViewBuilder private func detail(_ item: SidebarItem) -> some View {
        if let shell, shell.showsWeb(item), let id = WebSection.ids[item] {
            WebSectionView(shell: shell, section: id)
        } else {
            native(item).id(reloads)
        }
    }

    /// The web page reloads from the host; a native screen is rebuilt, and the host probed again (a web-only
    /// section waiting for the host shows its page once it answers).
    private func refresh() {
        if let shell, shell.showsWeb(section) { shell.reload(); return }
        reloads += 1
        Task { await shell?.probe() }
    }

    /// The SwiftUI screens: always for the native sections, and the fallback when the web UI is out of reach.
    @ViewBuilder private func native(_ item: SidebarItem) -> some View {
        switch item {
        case .overview, .system: OverviewView()
        case .learn, .journal, .veille, .traces, .agents, .postgres:
            // Web only: no SwiftUI screen behind them.
            ContentUnavailableView("\(item.title) indisponible", systemImage: item.symbol,
                                   description: Text("Le host ne sert pas l'interface web (/ui/)."))
        case .conversation: ConversationView()
        case .terminal: HermesTerminalView()
        case .commands: CommandsView()
        case .briefs: BriefsSectionView()
        case .results: ResultsView()
        case .approvals: ApprovalsView()
        case .runs: RunsView()
        case .direct: DirectView()
        case .models: ModelsView()
        case .prs: PullRequestsView()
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
    case pilotage, agents, savoir

    var title: String {
        switch self {
        case .pilotage: "Pilotage"
        case .agents: "Agents"
        case .savoir: "Savoir"
        }
    }

    /// In `SidebarHub.allCases` order.
    var items: [SidebarHub] { SidebarHub.allCases.filter { $0.group == self } }
}

/// One sidebar entry: a section, or several shown as tabs (2026-11-22: 21 entries were too many).
/// 2026-12-15: the Agents group holds what agents do — Terminal (Hermès beside what runs change), Runs
/// (with the topology and the live run), Commits; Commandes keeps what JT decides.
enum SidebarHub: String, CaseIterable, Hashable {
    case overview, commands, tasks, postgres, traces
    case terminal, runs, prs, commits
    case learn, memory, journal, veille, storage, jobs, wiki

    /// Its sections, in tab order; the first is the one a fresh hub opens on.
    var pages: [SidebarItem] {
        switch self {
        case .overview: [.overview, .briefs]
        case .commands: [.commands, .approvals, .results]
        case .terminal: [.terminal, .diffs, .modifs]
        case .runs: [.runs, .agents, .direct, .models]
        case .prs: [.prs]
        case .commits: [.commits]
        case .tasks: [.tasks]
        case .postgres: [.postgres]
        case .traces: [.traces]
        case .learn: [.learn]
        case .memory: [.memory]
        case .journal: [.journal]
        case .veille: [.veille]
        case .storage: [.storage]
        case .jobs: [.jobs]
        case .wiki: [.wiki]
        }
    }

    var group: SidebarGroup {
        switch self {
        case .overview, .commands, .tasks, .postgres, .traces: .pilotage
        case .terminal, .runs, .prs, .commits: .agents
        case .learn, .memory, .journal, .veille, .storage, .jobs, .wiki: .savoir
        }
    }

    var title: String { pages[0].title }

    var symbol: String { pages[0].symbol }
}

/// The tab each hub last showed, kept in SceneStorage as `hub=page;…`. Values: `remembering` returns a copy.
struct HubPages: Equatable {
    private let pages: [SidebarHub: SidebarItem]

    /// Entries that do not name a hub and one of its own pages are dropped.
    init(_ raw: String) {
        var pages: [SidebarHub: SidebarItem] = [:]
        for entry in raw.split(separator: ";") {
            let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, let hub = SidebarHub(rawValue: parts[0]),
                  let page = SidebarItem(rawValue: parts[1]), page.hub == hub else { continue }
            pages[hub] = page
        }
        self.pages = pages
    }

    private init(pages: [SidebarHub: SidebarItem]) { self.pages = pages }

    var raw: String {
        pages.map { "\($0.key.rawValue)=\($0.value.rawValue)" }.sorted().joined(separator: ";")
    }

    func page(for hub: SidebarHub) -> SidebarItem { pages[hub] ?? hub.pages[0] }

    func remembering(_ page: SidebarItem) -> HubPages {
        guard let hub = page.hub else { return self }
        return HubPages(pages: pages.merging([hub: page]) { _, new in new })
    }
}

/// The app's sections (pages), each shown by one `SidebarHub`; `rawValue` is the deep-link and storage name.
enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case overview, system, commands, briefs, results, approvals, runs, postgres, traces, tasks, agents
    case terminal, direct, diffs, commits, modifs, models, prs
    case learn, conversation, memory, journal, veille, storage, jobs, wiki

    var id: String { rawValue }

    /// The sidebar entry that shows it; nil for Conversation, which left the sidebar on 2026-11-22.
    var hub: SidebarHub? { SidebarHub.allCases.first { $0.pages.contains(self) } }

    /// Its label as a tab of a hub, where the section title alone would mislead.
    var tabTitle: String {
        switch self {
        case .terminal: "Hermès"
        case .diffs: "En cours"
        case .modifs: "Fil en direct"
        default: title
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
        case .postgres: "PostgreSQL"
        case .traces: "Traces"
        case .terminal: "Terminal"
        case .direct: "Direct"
        case .models: "Modèles"
        case .prs: "Pull requests"
        case .diffs: "Diffs"
        case .commits: "Commits"
        case .modifs: "Modifs"
        case .tasks: "Tâches"
        case .agents: "Agents"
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
        case .postgres: "cylinder.split.1x2"
        case .traces: "point.3.connected.trianglepath.dotted"
        case .terminal: "terminal"
        case .direct: "waveform.path.ecg"
        case .models: "square.stack.3d.up"
        case .prs: "arrow.triangle.pull"
        case .diffs: "plusminus"
        case .commits: "arrow.triangle.branch"
        case .modifs: "pencil.line"
        case .tasks: "checklist"
        case .agents: "flowchart"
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

/// The red count of new briefs, drawn like a Dock badge (the sidebar's `.badge` is grey).
struct NewBriefsBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.caption2.bold())
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color(nsColor: .systemRed)))
            .accessibilityLabel(count == 1 ? "1 brief nouveau" : "\(count) briefs nouveaux")
    }
}

/// Bottom of the sidebar (JT, 2026-12-01): restarts the AgentOS server (`launchctl kickstart -k`), after a
/// confirmation that names the runs the restart would kill.
struct RestartServerButton: View {
    @Environment(ControlModel.self) private var model
    @State private var warning: String?
    @State private var asking = false
    @State private var busy = false
    @State private var outcome: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                Task { await prepare() }
            } label: {
                Label(busy ? "Redémarrage…" : "Redémarrer AgentOS", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.borderless)
            .disabled(busy)
            .help("Relance le serveur AgentOS (launchctl kickstart -k gui/501/com.jean.agentos-server)")
            if let outcome { Text(verbatim: outcome).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("Redémarrer le serveur AgentOS ?", isPresented: $asking) {
            Button("Redémarrer", role: .destructive) { Task { await restart() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(verbatim: warning ?? "")
        }
    }

    private func prepare() async {
        let tasks = try? await model.client.tasks()
        warning = ServerRestart.warning(live: tasks.map(ServerRestart.live))
        outcome = nil
        asking = true
    }

    private func restart() async {
        busy = true
        let error = await Task.detached { ServerRestart.run() }.value
        busy = false
        outcome = error ?? "Serveur relancé à \(Date().formatted(date: .omitted, time: .shortened))"
    }
}
