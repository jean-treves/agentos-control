import AppKit
import SwiftUI

/// Pending briefs (spec §17.4): read, edit a draft, validate (Touch ID), launch a validated one, or move a
/// draft to the vault's `_corbeille` folder (Touch ID too; the host keeps the note).
/// Every field comes from the host (or from a note JT may have pasted): shown as plain text.
struct BriefsView: View {
    /// The catalogue's `passover` command: « Lancer » appears once T8.5 registers it.
    let passover: CommandSpec?
    @Environment(ControlModel.self) private var model
    @State private var briefs: [BriefSummary] = []
    @State private var editing: BriefDetail?
    /// false until the first successful load: a list being fetched is not an empty list.
    @State private var loaded = false
    /// The last poll failed; cleared by the next one that succeeds.
    @State private var loadError: String?
    /// Outcome of JT's last action (open, validate, launch).
    @State private var message: String?
    /// A validation or launch is in flight (Touch ID included): no second click.
    @State private var busy = false
    /// Last successful read, for « mis à jour il y a … ».
    @State private var updatedAt: Date?

    var body: some View {
        List(briefs) { brief in
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: brief.title).font(.headline)
                    Text(verbatim: [brief.project, Self.outputLabel(brief.outputMode),
                                    ApprovalOrigin.modeLabel(brief.agenticMode), brief.origin].joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(verbatim: brief.status).font(.caption).foregroundStyle(brief.isValidated ? .green : .orange)
                Button("Ouvrir…") { Task { await open(brief.name) } }
                Button("Obsidian") { NSWorkspace.shared.open(Self.obsidianURL(for: brief.name)) }
                if !brief.isValidated {
                    Button("Valider") { run { await validate(brief.name, shown: brief.sha256) } }.disabled(busy)
                } else if let passover {
                    Button("Lancer") { run { await launch(passover, brief.name) } }.disabled(busy)
                }
                if brief.isDeletable {  // the host refuses the others (sealed, launched): no dead button
                    Button("Supprimer", role: .destructive) { run { await delete(brief.name) } }.disabled(busy)
                }
            }
        }
        .overlay {
            if !loaded {
                if loadError == nil { ProgressView("Chargement des briefs…") }
            } else if briefs.isEmpty {
                ContentUnavailableView("Aucun brief en attente", systemImage: "doc.text")
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Spacer()
                if let updatedAt {
                    TimelineView(.periodic(from: .now, by: 5)) { _ in
                        Text("mis à jour \(updatedAt, format: .relative(presentation: .named))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let batch = BriefsBatch.label(for: briefs) {
                    Button(batch) { run { await runBatch() } }.disabled(busy)
                }
                Button("Rafraîchir") { Task { await load() } }
            }
            .padding([.horizontal, .top], 8)
        }
        .safeAreaInset(edge: .bottom) {
            if let shown = loadError ?? message {
                Text(verbatim: shown).font(.caption).foregroundStyle(.secondary).padding(6)
            }
        }
        .sheet(item: $editing) { detail in
            BriefEditor(detail: detail) { text in await save(detail.name, text) }
        }
        // First read on appearance; then none while every window of the app is hidden (minimised,
        // behind others, other Space).
        .task { await pollEvery(.seconds(10)) { if !loaded || NSApp.occlusionState.contains(.visible) { await load() } } }
    }

    static func obsidianURL(for name: String) -> URL {
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "vault", value: "JT-Vault"),
                                 URLQueryItem(name: "file", value: "05-Agent-OS/passover/\(name)")]
        return components.url ?? URL(string: "obsidian://")!
    }

    static func outputLabel(_ mode: String) -> String {
        ["diagnostic": "Diagnostic", "pr": "Essai + PR", "yolo": "YOLO"][mode] ?? mode
    }

    private func load() async {
        do {
            briefs = try await model.client.briefs()
            loaded = true
            updatedAt = .now
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        guard !busy else { return }
        busy = true  // set before the Task starts: a fast second click finds it already taken
        Task {
            await work()
            busy = false
        }
    }

    private func open(_ name: String) async {
        do { editing = try await model.client.brief(name) } catch { message = error.localizedDescription }
    }

    /// nil: saved, the editor closes. Otherwise the reason (409 launched, 400, token…) shown in the editor.
    private func save(_ name: String, _ text: String) async -> String? {
        do {
            try await model.client.saveBrief(name, text: text)
            message = "\(name) : brouillon enregistré, à valider de nouveau"
            await load()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func validate(_ name: String, shown: String?) async {
        message = await model.validateBrief(name, shown: shown)
            ? "\(name) : validé, sha256 au journal"
            : model.failureReason
        await load()
    }

    /// Touch ID in the model; the note is moved to the vault's corbeille, never destroyed.
    private func delete(_ name: String) async {
        message = await model.deleteBrief(name).map { "\(name) : déplacé dans \($0)" } ?? model.failureReason
        await load()
    }

    /// One Touch ID for every draft (« Valider tout »), else for every validated brief (« Lancer tout »).
    private func runBatch() async {
        let drafts = briefs.filter(\.isDraft)
        let report: BatchReport
        if !drafts.isEmpty {
            report = await model.validateBriefs(drafts.map { (name: $0.name, shown: $0.sha256) })
        } else if let passover {
            report = await model.runCommandBatch(passover, paramsList: briefs.filter(\.isValidated).map { ["brief": $0.name] })
        } else {
            return
        }
        message = BriefsBatch.message(report)
        await load()
    }

    private func launch(_ spec: CommandSpec, _ name: String) async {
        let launch = await model.runCommand(spec, params: ["brief": name])
        message = launch.map(CommandsView.summary) ?? model.failureReason
        await load()
    }
}

/// The batch button left of « Rafraîchir » (JT 2026-12-16): drafts (0) become validated (1), then all launch.
enum BriefsBatch {
    /// « Valider tout (N) » while a draft is listed, else « Lancer tout (N) », else no button.
    static func label(for briefs: [BriefSummary]) -> String? {
        let drafts = briefs.filter(\.isDraft).count
        if drafts > 0 { return "Valider tout (\(drafts))" }
        let validated = briefs.filter(\.isValidated).count
        return validated > 0 ? "Lancer tout (\(validated))" : nil
    }

    /// « 5 validés, 1 refusé : x.md — raison » or « 3 lancés ».
    static func message(_ report: BatchReport) -> String {
        guard !report.cancelled else { return ControlModel.notConfirmed }
        let verb = report.kind == .validate ? "validé" : "lancé"
        var text = counted(report.done.count, verb)
        if !report.refused.isEmpty {
            text += ", " + counted(report.refused.count, "refusé") + " : "
                + report.refused.map { "\($0.name) — \($0.reason)" }.joined(separator: " ; ")
        }
        return text
    }

    private static func counted(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count > 1 ? "s" : "")" }
}

/// The whole note, editable; saving always yields a draft (spec §17.4).
struct BriefEditor: View {
    let detail: BriefDetail
    /// nil: saved. A sentence: refused, shown here with the sheet kept open.
    let save: (String) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: "\(detail.name) · \(detail.status) · \(detail.sha256.prefix(19))…")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $text).font(.body.monospaced())
            if let error { Text(verbatim: error).font(.callout).foregroundStyle(.red) }
        }
        .padding()
        .frame(minWidth: 640, minHeight: 480)
        .onAppear { text = detail.text }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer (brouillon)") {
                    saving = true
                    error = nil
                    Task {
                        error = await save(text)
                        saving = false
                        if error == nil { dismiss() }
                    }
                }
                .disabled(text == detail.text || saving)
            }
        }
    }
}

/// The Briefs section: the pending briefs, with the catalogue's `passover` command for « Lancer ».
struct BriefsSectionView: View {
    @Environment(ControlModel.self) private var model
    @State private var passover: CommandSpec?

    var body: some View {
        BriefsView(passover: passover)
            .task { passover = (try? await model.client.commands())?.first { $0.name == "passover" } }
    }
}
