import Foundation

/// Where an approval request comes from (spec §17.5, decision H7): engine, executor model, run,
/// agentic mode, and the reason it reached JT. Every string is shown as plain text: the model and the
/// reason come from the host, never from JT.
nonisolated enum ApprovalOrigin {
    static let modeLabels = ["manual": "Manuel", "accept_diffs": "Accepter les diffs", "auto": "Auto"]

    static func modeLabel(_ mode: String) -> String { modeLabels[mode] ?? mode }

    /// Out of mandate (decision D16) the host's `approve` stops the run and drafts a widened brief that waits for JT's
    /// validation in the briefs pane of Commandes, and `deny` lets the run continue without. Yes and no would mislead
    /// (JT clicked « Relancer avec ce mandat » meaning to refuse, E2E 32): the buttons say what happens.
    static func isOutOfMandate(_ approval: Approval) -> Bool { approval.actionClass == "out_of_mandate" }

    /// A `network` request (T8.4d): approving opens the rule for this run only, denying leaves it shut, and the run goes
    /// on either way; nothing is relaunched. It wins over out of mandate: nothing stops and no brief is drafted there.
    static func isNetwork(_ approval: Approval) -> Bool { approval.capability == "network" }

    /// Refusing is the likely answer out of mandate; on a network card the run goes on too. Its label is the same on
    /// the card and in the banner.
    static let refuseLabel = "Refuser : le run continue sans"
    static let allowHostLabel = "Autoriser cet hôte : le run continue (Touch ID)"
    /// The banner's button for a network request: shorter than the card's, but it still says the run continues.
    static let allowHostBannerLabel = "Autoriser : le run continue (Touch ID)"
    static let networkNote = "La règle s'ouvre pour ce run seulement ; rien n'est relancé."
    /// The banner's button for `approve`: shorter than the card's label, but it still says the run stops.
    static let widenBannerLabel = "Élargir : arrêter le run (Touch ID)"

    /// One button of a card: its label, the host decision it sends (`approve` or `deny`) and how it is drawn.
    /// The label and the decision travel together, so the card cannot put « Élargir… » on a `deny` (E2E 32).
    nonisolated struct Choice: Equatable, Sendable, Identifiable {
        let title: String
        let approves: Bool
        let prominent: Bool
        let destructive: Bool
        var id: Bool { approves }  // a card has one button per host decision
    }

    /// A card's buttons in display order, the highlighted one first, and the line under them.
    nonisolated struct Wording: Equatable, Sendable {
        let choices: [Choice]
        let note: String?
        /// One button above the other: the labels are too long for two side by side in the menu bar popover.
        var stacked = false
    }

    static func wording(for approval: Approval) -> Wording {
        if isNetwork(approval) {
            // Neither answer stops the run, so neither is destructive; the host asked, JT allows or not.
            return Wording(
                choices: [
                    Choice(title: allowHostLabel, approves: true, prominent: true, destructive: false),
                    Choice(title: refuseLabel, approves: false, prominent: false, destructive: false),
                ], note: networkNote, stacked: true)
        }
        guard isOutOfMandate(approval) else {
            return Wording(
                choices: [
                    Choice(title: "Approuver (Touch ID)", approves: true, prominent: true, destructive: false),
                    Choice(title: "Refuser", approves: false, prominent: false, destructive: true),
                ], note: nil)
        }
        // Refusing lets the run go on: the likely answer, so the highlighted one. Widening the mandate stops the run.
        return Wording(
            choices: [
                Choice(title: refuseLabel, approves: false, prominent: true, destructive: false),
                Choice(
                    title: "Élargir le mandat : arrêter le run, nouveau brief (Touch ID)",
                    approves: true, prominent: false, destructive: false),
            ], note: "Le brief élargi attendra ta validation dans Commandes (volet des briefs).", stacked: true)
    }

    /// What Touch ID says for `approve`: out of mandate it stops the run, so it does not say « approuver »; for a
    /// network request it opens the rule for this run and the run goes on.
    static func approveReason(_ approval: Approval) -> String {
        if isNetwork(approval) { return "autoriser cet hôte pour ce run : le run continue" }
        let what = approval.capability ?? "une action"
        return isOutOfMandate(approval)
            ? "élargir le mandat de « \(what) » : le run s'arrête" : "approuver « \(what) » pour AgentOS"
    }

    static func label(_ approval: Approval) -> String {
        let engine: String? = switch approval.originEngine {
        case "hermes-cli": approval.originModel.map { "\($0) via Hermès" } ?? "Hermès"
        case "conversation": "Conversation avec Sonnet"
        case let other?: other
        case nil: nil
        }
        let parts = [engine, approval.runId.map { "run \($0.prefix(8))" }, approval.originMode.map(modeLabel)]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    /// Why the request reached JT, on a line of its own: sharing the origin line, it was cut after « hors mandat ·
    /// hors… » in the popover and JT refused a false alarm without reading it (2026-11-22, run 3fb545b3).
    static func why(_ approval: Approval) -> String? {
        if isOutOfMandate(approval) { return approval.reason.map { "Hors mandat : \($0)" } ?? "Hors mandat" }
        return approval.reason
    }

    /// Why the host's reason matters and what to click, in plain words, out of mandate only (JT, 2026-12-16: run
    /// 08d905dd wanted `git init` in /tmp, and the card showed the rule without its reason). Keyed on the prefixes
    /// `kernel/mailbox.py › out_of_mandate` returns; an unknown one still says what each button does.
    static func explanation(_ approval: Approval) -> String? {
        guard isOutOfMandate(approval) else { return nil }
        let reason = approval.reason ?? ""
        let refuse = "Refuser : le run continue sans."
        if reason.hasPrefix("hors du worktree : chemin illisible") {
            return "Le chemin n'est pas lisible tel quel (variable, guillemets) : on ne peut pas dire où la commande "
                + "écrit. Sans preuve qu'elle reste dans le worktree, \(refuse)"
        }
        if reason.hasPrefix("hors du worktree : ") {
            let path = reason.dropFirst("hors du worktree : ".count)
            return "Le run veut agir sur \(path), hors de son dossier de travail (worktree). Son mandat l'y limite : "
                + "ce qu'il crée ailleurs échappe à la relecture et à la fusion. Des fichiers temporaires vont dans le "
                + "tmp_path de pytest ou dans le worktree. \(refuse) Élargir seulement si la tâche exige vraiment "
                + "ce chemin."
        }
        switch reason {
        case "push":
            return "Le run veut pousser vers un dépôt distant. Hermès ne pousse jamais : tu relis et fusionnes en "
                + "local, dans Pull requests. \(refuse)"
        case "secrets":
            return "La commande touche un secret (.env, clé, trousseau, ~/.ssh). L'exécutant est un modèle servi par "
                + "un tiers : un secret lu peut partir dans son contexte. \(refuse)"
        case "réseau":
            return "La commande sort sur le réseau, que le bac à sable n'a pas : la tâche doit se faire hors ligne "
                + "(tests avec un faux client). \(refuse)"
        case "chemin qui remonte hors du worktree (..)":
            return "La commande remonte d'un dossier (..) et peut sortir du worktree, vers le dépôt de JT ou au-delà. "
                + refuse
        default:
            break
        }
        if reason.hasPrefix("cd vers") {
            return "La commande change de dossier vers ton dossier personnel ou un chemin qu'elle ne nomme pas : la "
                + "suite agirait hors du worktree. \(refuse)"
        }
        if reason.hasPrefix("ambigu") {
            return "Le texte ne dit pas où la commande agit (variable, substitution) : par prudence, la demande vient "
                + "à toi. Lis la commande ; au moindre doute, refuse : le run continue sans."
        }
        return "Hors du mandat du brief. \(refuse) Élargir arrête le run et prépare un brief élargi à valider."
    }

    static let previewLength = 160

    /// The command's first non-empty line, cut at `previewLength`, and how many lines follow: an inline script showed
    /// as its first line and « … », the rest out of sight.
    static func commandPreview(_ command: String) -> String {
        let lines = command.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = lines.firstIndex(where: { !$0.isEmpty }) else { return "" }
        let rest = lines[(first + 1)...].lastIndex { !$0.isEmpty }.map { $0 - first } ?? 0
        let head = lines[first].count > previewLength ? lines[first].prefix(previewLength) + "…" : lines[first]
        return rest > 0 ? "\(head) (+\(rest) lignes)" : String(head)
    }

    /// Distinct engines of the open requests, for the filter ("" = origin unknown).
    static func engines(_ approvals: [Approval]) -> [String] {
        Array(Set(approvals.map { $0.originEngine ?? "" })).sorted()
    }
}
