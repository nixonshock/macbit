import Foundation

/// Blocks found inside the chart window, persisted so the dots survive a restart.
/// Seeded from mempool.space's per-block fee-rate series (which carries the height
/// and timestamp of the last 128 blocks) and extended live whenever the tip moves.
final class BlockMarkers {
    private(set) var markers: [BlockMarker] = []
    private let key = "blockMarkers"
    private let window: TimeInterval = 4 * 60 * 60

    var onUpdate: (([BlockMarker]) -> Void)?

    init() {
        load()
        trim()
    }

    func record(height: Int, at timestamp: Double) {
        guard height > 0, timestamp > 0 else { return }
        guard !markers.contains(where: { $0.height == height }) else { return }
        markers.append(BlockMarker(height: height, t: timestamp))
        markers.sort { $0.t < $1.t }
        trim()
        save()
        onUpdate?(markers)
    }

    /// Backfill only when the window is thin — a running app already has the tip
    /// and every block since it launched.
    func needsSeed(count: Int = 6) -> Bool {
        if markers.count < count { return true }
        // A window that starts well inside the last four hours is missing its head —
        // the app was closed earlier, and counting what is here would undercount the
        // blocks-in-window figure instead of showing it wrong silently.
        guard let first = markers.first else { return true }
        return first.t > Date().timeIntervalSince1970 - window + 900
    }

    func seed(_ points: [(height: Int, t: Double)]) {
        let cutoff = Date().timeIntervalSince1970 - window
        var seen = Set(markers.map { $0.height })
        for point in points where point.t >= cutoff && !seen.contains(point.height) {
            markers.append(BlockMarker(height: point.height, t: point.t))
            seen.insert(point.height)
        }
        markers.sort { $0.t < $1.t }
        trim()
        save()
        onUpdate?(markers)
    }

    private func trim(now: Double = Date().timeIntervalSince1970) {
        let cutoff = now - window
        markers.removeAll { $0.t < cutoff }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([BlockMarker].self, from: data) else { return }
        markers = decoded.sorted { $0.t < $1.t }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(markers) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
