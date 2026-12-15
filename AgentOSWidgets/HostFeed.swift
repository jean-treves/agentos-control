import Foundation
import ImageIO

/// What a widget shows: the data, or why there is none (route not deployed yet, host down).
enum Load<Value: Sendable>: Sendable {
    case ok(Value)
    case unavailable(String)
}

/// Read-only GETs to the local host. They carry no token (the host's GETs are open on 127.0.0.1),
/// so the extension never touches the app's Keychain item.
enum HostFeed {
    static let base = URL(string: "http://127.0.0.1:3107")!
    static let refresh: TimeInterval = 15 * 60
    /// Absolute, so it wins over `base`: the list lives on the Trinagochi server, not on the host.
    static let shortcutsURL = "http://127.0.0.1:8420/api/shortcuts"
    private static let timeout: TimeInterval = 8
    /// Widgets have a small memory budget: charts are shrunk to this many pixels on the long side.
    private static let maxImagePixels = 700

    static func get<T: Decodable>(_ type: T.Type, _ path: String) async -> Load<T> {
        guard let url = URL(string: path, relativeTo: base) else { return .unavailable("Adresse invalide") }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 { return .unavailable("Indisponible") }
            guard code == 200 else { return .unavailable("Hôte : HTTP \(code)") }
            return .ok(try HostJSON.decode(type, from: data))
        } catch is DecodingError {
            return .unavailable("Réponse illisible")
        } catch {
            return .unavailable("Hôte AgentOS injoignable")
        }
    }

    /// The chart, downscaled; nil when it cannot be fetched (the widget then shows the caption only).
    static func image(_ url: URL) async -> CGImage? {
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: timeout)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxImagePixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: per widget

    static func agentOS(now: Date = .now) async -> Load<AgentOSSnapshot> {
        async let health = get(MacHealth.self, "/api/activity")
        async let runs = get(RunsPage.self, "/api/runs?limit=12")
        async let pending = get(PendingPage.self, "/api/approvals/pending")
        async let tasks = get(TasksPage.self, "/api/tasks")
        guard case .ok(let page) = await runs else {
            if case .unavailable(let why) = await runs { return .unavailable(why) }
            return .unavailable("Indisponible")
        }
        // ponytail: same 12 h horizon as the host's widget route; an older "running" is an orphan.
        let horizon = now.addingTimeInterval(-12 * 3600)
        let running = page.runs.filter { $0.status == "running" && ($0.updatedAt?.date ?? now) > horizon }
        var snapshot = AgentOSSnapshot(health: nil, running: Array(running.prefix(3)),
                                       recent: Array(page.runs.filter { $0.status != "running" }.prefix(3)),
                                       approvals: 0, next: nil)
        if case .ok(let value) = await health { snapshot.health = value }
        if case .ok(let value) = await pending { snapshot.approvals = value.pending.count }
        if case .ok(let value) = await tasks { snapshot.next = value.nextSlot(after: now) }
        return .ok(snapshot)
    }

    static func graph() async -> Load<GraphOfDay> {
        switch await get(DayGraphs.self, "/api/newsletters/graphs") {
        case .unavailable(let why): return .unavailable(why)
        case .ok(let day):
            guard let graph = day.featured else { return .unavailable("Pas de graphe aujourd'hui") }
            let image = if let url = graph.imageUrl { await image(url) } else { CGImage?.none }
            return .ok(GraphOfDay(graph: graph, image: image))
        }
    }
}

struct GraphOfDay: @unchecked Sendable {  // CGImage is immutable once created.
    let graph: DayGraphs.Graph
    let image: CGImage?
}
