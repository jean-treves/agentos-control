import AppKit
import SwiftTerm
import SwiftUI

/// What `hermes` starts with. The app inherits launchd's bare PATH, so Hermès is started by its
/// full path, in JT's home, with the PATH his shell gives it (uv, git and brew must resolve).
struct HermesLaunch: Equatable {
    let executable: String
    let directory: String
    let environment: [String]
}

/// The app's one Hermès session (JT, 2026-12-15). It lives as long as the app: leaving the tab for
/// En cours or Fil en direct never ends the conversation.
@Observable final class HermesSession: NSObject, LocalProcessTerminalViewDelegate {
    static let shared = HermesSession()

    /// Bumped by each new session: the tab rebuilds its host around the new terminal view.
    private(set) var generation = 0
    /// The last session's exit code; nil while one runs or before the first.
    private(set) var exitCode: Int32?
    private(set) var isRunning = false
    /// Between launch and Hermès' first byte (~5 s of imports): the tab says so instead of a blank pane.
    private(set) var isStarting = false
    /// Observed: the tab first renders before any session and must redraw once this is set.
    private(set) var view: LocalProcessTerminalView?

    let launch = HermesSession.launch(home: NSHomeDirectory(), environment: ProcessInfo.processInfo.environment)

    var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: launch.executable) }

    nonisolated static func launch(home: String, environment: [String: String]) -> HermesLaunch {
        let path = ["\(home)/.local/bin", "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin",
                    environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"].joined(separator: ":")
        var env = environment.filter { !["PATH", "TERM", "COLORTERM"].contains($0.key) }
        env["LANG"] = env["LANG"] ?? "fr_FR.UTF-8"
        let pairs = env.map { "\($0.key)=\($0.value)" }.sorted()
        return HermesLaunch(executable: "\(home)/.local/bin/hermes", directory: home,
                            environment: pairs + ["TERM=xterm-256color", "COLORTERM=truecolor", "PATH=\(path)"])
    }

    /// Starts a session unless one runs; the tab calls it each time it appears.
    func start() {
        guard !isRunning, exitCode == nil, isInstalled else { return }
        begin()
    }

    /// Ends the running session, if any, and opens a fresh one in a new view.
    func restart() {
        view?.terminate()
        begin()
    }

    private func begin() {
        let terminal = HermesTerminal(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        terminal.onFirstOutput = { [weak self] in self?.isStarting = false }
        terminal.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        terminal.nativeForegroundColor = .textColor
        terminal.nativeBackgroundColor = .textBackgroundColor
        terminal.caretColor = .controlAccentColor
        terminal.processDelegate = self
        view = terminal
        exitCode = nil
        isRunning = true
        isStarting = true
        generation += 1
        terminal.startProcess(executable: launch.executable, args: [], environment: launch.environment,
                              execName: "hermes", currentDirectory: launch.directory)
    }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in
            // A session replaced by Nouvelle session ends after its successor started: ignore it.
            guard source === self.view else { return }
            self.isRunning = false
            self.isStarting = false
            self.exitCode = exitCode ?? -1
        }
    }
}

/// Terminal › Hermès: an interactive `hermes` in a real terminal, beside what the runs change.
struct HermesTerminalView: View {
    @State private var session = HermesSession.shared
    @State private var confirmRestart = false

    var body: some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if session.isRunning { confirmRestart = true } else { session.restart() }
                    } label: {
                        Label("Nouvelle session", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(!session.isInstalled)
                    .help("Nouvelle session Hermès")
                }
            }
            .confirmationDialog("Arrêter la session Hermès en cours ?", isPresented: $confirmRestart) {
                Button("Nouvelle session", role: .destructive) { session.restart() }
            } message: {
                Text("La conversation en cours sera perdue.")
            }
            .onAppear { session.start() }
    }

    @ViewBuilder private var content: some View {
        if !session.isInstalled {
            ContentUnavailableView {
                Label("Hermès introuvable", systemImage: "terminal")
            } description: {
                Text("Aucun exécutable à \(session.launch.executable). Installe Hermès, puis rouvre cet onglet.")
            }
        } else if let view = session.view {
            TerminalHost(terminal: view)
                .id(session.generation)
                .overlay {
                    if session.isStarting {
                        ProgressView("Démarrage d'Hermès…")
                            .controlSize(.small)
                            .foregroundStyle(.secondary)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let code = session.exitCode { ended(code) }
                }
        } else {
            // Before the first session: an empty body never appears, so onAppear would never start one.
            Color(nsColor: .textBackgroundColor)
        }
    }

    private func ended(_ code: Int32) -> some View {
        HStack {
            Label(code == 0 ? "Session Hermès terminée." : "Hermès s'est arrêté (code \(code)).",
                  systemImage: code == 0 ? "checkmark.circle" : "exclamationmark.triangle")
            Spacer()
            Button("Relancer Hermès") { session.restart() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// Hosts the session's terminal view, which outlives this host: it is detached from the previous one.
private struct TerminalHost: NSViewRepresentable {
    let terminal: LocalProcessTerminalView

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        terminal.removeFromSuperview()
        terminal.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(terminal)
        NSLayoutConstraint.activate([
            terminal.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            terminal.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            terminal.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            terminal.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
        ])
        // Typing goes straight to Hermès once the tab shows.
        DispatchQueue.main.async { terminal.window?.makeFirstResponder(terminal) }
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Tells the session when Hermès first writes, which ends the « Démarrage » state.
private final class HermesTerminal: LocalProcessTerminalView {
    var onFirstOutput: (() -> Void)?

    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        guard let first = onFirstOutput else { return }
        onFirstOutput = nil
        first()
    }
}
