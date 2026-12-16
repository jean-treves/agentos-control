import AppKit
import SwiftUI
import Testing
@testable import AgentOSControl

@Suite struct SidebarTests {
    /// 13 entries instead of 21 (2026-11-22), 14 with Agents (2026-11-26): Aperçu, Commandes and Code hold their former sections as tabs;
    /// Conversation leaves the sidebar (Passover does its job) but keeps its page.
    @Test func hubsInTheOrderOfTheSidebar() {
        // 2026-12-15: Code becomes Agents; Terminal runs Hermès beside what the runs change.
        #expect(SidebarGroup.allCases.map(\.title) == ["Pilotage", "Agents", "Savoir"])
        #expect(SidebarGroup.allCases.map { $0.items.map(\.title) } == [
            ["Aperçu", "Commandes", "Tâches", "PostgreSQL", "Traces"],
            ["Terminal", "Runs", "Pull requests", "Commits"],
            ["Apprendre", "Mémoire", "Journal", "Veille", "Stockage", "Veille emploi", "Wiki"],
        ])
        #expect(SidebarGroup.allCases.flatMap(\.items).count == SidebarHub.allCases.count)
        #expect(Set(SidebarHub.allCases.map(\.symbol)).count == SidebarHub.allCases.count)
    }

    @Test func mergedHubsShowTheirSectionsAsTabs() {
        #expect(SidebarHub.overview.pages == [.overview, .briefs])
        #expect(SidebarHub.commands.pages == [.commands, .approvals, .results])
        #expect(SidebarHub.terminal.pages == [.terminal, .diffs, .modifs])
        #expect(SidebarHub.terminal.pages.map(\.tabTitle) == ["Hermès", "En cours", "Fil en direct"])
        #expect(SidebarHub.runs.pages == [.runs, .agents, .direct, .models] && SidebarHub.runs.title == "Runs")
        #expect(SidebarHub.commits.pages == [.commits])
        #expect(SidebarHub.prs.pages == [.prs] && SidebarHub.prs.title == "Pull requests")
        #expect(SidebarHub.tasks.pages == [.tasks] && SidebarHub.tasks.title == "Tâches")
        #expect(SidebarHub.postgres.pages == [.postgres] && SidebarHub.postgres.title == "PostgreSQL")
        // The pages keep their own titles and symbols: deep links, web ids and empty states use them.
        #expect(SidebarItem.system.symbol == "cpu" && SidebarItem.results.symbol == "doc.text.magnifyingglass")
    }

    @Test func everySectionButConversationAndSystemIsInExactlyOneHub() {
        for item in SidebarItem.allCases where item != .conversation && item != .system {
            #expect(SidebarHub.allCases.filter { $0.pages.contains(item) }.count == 1, "\(item)")
            #expect(item.hub?.pages.contains(item) == true)
        }
        #expect(SidebarItem.conversation.hub == nil)
        #expect(SidebarItem.system.hub == nil)
        // A section without a hub (conversation or system, stored or linked) opens Aperçu instead.
        #expect(MainView.visible(.conversation) == .overview && MainView.visible(.system) == .overview && MainView.visible(.runs) == .runs)
    }

    /// A click on a hub reopens the tab it last showed; the memory survives as one SceneStorage string.
    @Test func hubsRememberTheirLastTab() {
        let fresh = HubPages("")
        #expect(fresh.page(for: .commands) == .commands && fresh.page(for: .terminal) == .terminal)
        let later = fresh.remembering(.approvals).remembering(.modifs)
        #expect(later.page(for: .commands) == .approvals && later.page(for: .terminal) == .modifs)
        #expect(fresh.page(for: .commands) == .commands)  // a new value, the old one unchanged
        #expect(HubPages(later.raw) == later)
        // Stale or forged entries are dropped: a page from another hub, an unknown name, no hub at all.
        #expect(HubPages("commands=wiki;bogus=runs;code=commits;x").page(for: .commands) == .commands)
        // `code` was a hub until 2026-12-15: its stored tab is forgotten, Terminal opens on Hermès.
        #expect(HubPages("code=commits;terminal=diffs").page(for: .terminal) == .diffs)
        #expect(HubPages("code=commits").page(for: .commits) == .commits)
        #expect(fresh.remembering(.conversation) == fresh)
    }

    /// The rows must be tagged with the SidebarItem itself (`id: \.self`), or the `SidebarItem?`
    /// selection binding never matches them: no row is highlighted and a click sets nil.
    @MainActor @Test func sidebarHighlightsTheCurrentSectionAtLaunch() async {
        let recorder = RequestRecorder()
        let model = ControlModel(
            client: makeClient(recorder: recorder), presence: .deviceOwner, notifier: nil, socket: nil)
        // Borderless, off screen: not a titled window, so it cannot move the Dock icon that
        // AppDelegateTests drive on the same NSApp.
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 640),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MainView().environment(model))
        window.orderFront(nil)
        defer {
            window.close()
            window.contentView = nil
        }

        var table: NSTableView?
        // Row 0 is the « Pilotage » header, so the Aperçu hub is row 1; each header is a row of its own.
        let overviewRow = 1
        for _ in 0..<50 where table?.selectedRow != overviewRow {
            try? await Task.sleep(for: .milliseconds(100))
            table = firstTable(in: window.contentView)
        }
        #expect(table?.numberOfRows == SidebarHub.allCases.count + SidebarGroup.allCases.count)
        #expect(table?.selectedRow == overviewRow)
    }

    /// A click on an approval's notification switches to Approbations, except while a sheet is open: leaving the
    /// section removes the view that presents it, and the sheet with what JT typed (a Drawback prompt, a
    /// delegation review, Ménage). The request stays pending until he opens the section himself.
    @MainActor @Test func aRevealSwitchesSectionUnlessASheetIsOpen() {
        func window() -> NSWindow {
            let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            return window
        }
        #expect(MainView.shouldSwitchSection(revealed: "a1", windows: []))
        #expect(MainView.shouldSwitchSection(revealed: "a1", windows: [window(), window()]))
        #expect(!MainView.shouldSwitchSection(revealed: "a1", windows: [window(), SheetedWindow(), window()]))
        #expect(!MainView.shouldSwitchSection(revealed: nil, windows: []))  // nothing was asked for
    }

    private func firstTable(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { firstTable(in: $0) }.first
    }
}

/// A window that reports a sheet attached, without running AppKit's modal machinery in the test host.
private final class SheetedWindow: NSWindow {
    private let attached = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
    override var attachedSheet: NSWindow? { attached }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        attached.isReleasedWhenClosed = false
    }
}
