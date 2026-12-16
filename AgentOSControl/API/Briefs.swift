import Foundation

/// `GET /api/briefs` row (kernel/briefs.py `list_briefs`): a pending brief, draft or validated.
nonisolated struct BriefSummary: Decodable, Sendable, Hashable, Identifiable {
    let name: String
    let title: String
    let status: String
    let origin: String
    let project: String
    let outputMode: String
    let agenticMode: String
    /// The listed version's seal, sent back by « Valider » (host refuses it once the text changed).
    /// Optional: a host older than this field still validates without it.
    let sha256: String?

    var id: String { name }
    var isValidated: Bool { status == "validé" }
    var isDraft: Bool { status == "brouillon" }
    /// What the host's `DELETE /api/briefs/{name}` accepts: a draft or an abandoned brief, never a
    /// sealed or launched one (kernel/briefs.py `DELETABLE`); the row shows « Supprimer » to these alone.
    var isDeletable: Bool { status == "brouillon" || status == "abandonné" }
}

/// `GET /api/briefs/{name}`: the whole note (header included) and its seal (spec §17.4).
nonisolated struct BriefDetail: Decodable, Sendable, Hashable, Identifiable {
    let name: String
    let text: String
    let status: String
    let sha256: String

    var id: String { name }
}

nonisolated struct BriefsEnvelope: Decodable { let briefs: [BriefSummary] }
nonisolated struct BriefValidation: Decodable { let sha256: String }
/// `DELETE /api/briefs/{name}`: where the note went, relative to the vault (`…/passover/_corbeille/<name>`).
nonisolated struct BriefDeletion: Decodable { let trash: String }

/// What one « Valider tout » / « Lancer tout » did: the briefs the host took, and each refusal with its reason.
/// `cancelled`: Touch ID was not confirmed, nothing was sent.
nonisolated struct BatchReport: Equatable, Sendable {
    enum Kind: Sendable { case validate, launch }
    struct Refusal: Equatable, Sendable {
        let name: String
        let reason: String
    }

    let kind: Kind
    let done: [String]
    let refused: [Refusal]
    var cancelled = false
}
