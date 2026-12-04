import Foundation

struct PriceSample: Codable {
    var t: Double
    var p: Double
}

/// Rolling price window, persisted so the "last hour" comparison works across
/// relaunches instead of needing an hour of uptime first. Samples are cheap
/// (16 bytes each); the window is trimmed to two hours.
final class PriceHistory {
    private var samples: [PriceSample] = []
    private var lastSaved: Double = 0
    private let key = "priceSamples"
    private let window: TimeInterval = 2 * 60 * 60

    init() {
        load()
    }

    func record(_ price: Double, at date: Date = Date()) {
        guard price > 0 else { return }
        let now = date.timeIntervalSince1970
        if let last = samples.last, now - last.t < 45 {
            samples[samples.count - 1] = PriceSample(t: now, p: price)
        } else {
            samples.append(PriceSample(t: now, p: price))
        }
        let cutoff = now - window
        samples.removeAll { $0.t < cutoff }
        if samples.count > 400 {
            samples.removeFirst(samples.count - 400)
        }
        if now - lastSaved > 300 {
            lastSaved = now
            save()
        }
    }

    /// Percentage move against the sample closest to one hour ago. Returns nil
    /// until there is at least 45 minutes of history, so a fresh install cannot
    /// alert off a five minute wiggle and call it an hourly move.
    func changePerHour(now: Date = Date()) -> Double? {
        let current = now.timeIntervalSince1970
        guard let latest = samples.last, current - latest.t < 900 else { return nil }
        let cutoff = current - 3600
        guard let reference = samples.last(where: { $0.t <= cutoff }), reference.p > 0 else { return nil }
        guard latest.t - reference.t >= 2700 else { return nil }
        return (latest.p / reference.p - 1) * 100
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([PriceSample].self, from: data) else { return }
        samples = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(samples) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
