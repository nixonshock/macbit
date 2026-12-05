import Foundation

struct PriceSample: Codable {
    var t: Double
    var p: Double
}

/// Rolling four hour price window. Live samples come from each refresh; after a
/// cold start the window is backfilled from CoinGecko's five minute history so the
/// chart has shape immediately. Samples are 16 bytes, the window is trimmed on
/// every write, and the stored currency is tracked so switching fiat currency
/// cannot mix two scales in one chart.
final class PriceHistory {
    private var samples: [PriceSample] = []
    private var lastSaved: Double = 0
    private let key = "priceSamples"
    private let currencyKey = "priceSamplesCurrency"
    private let window: TimeInterval = 4 * 60 * 60
    private let maxSamples = 600

    /// Called on the main thread whenever the series changes.
    var onUpdate: (([PriceSample]) -> Void)?

    init() {
        load()
        trim(now: Date().timeIntervalSince1970)
    }

    var series: [PriceSample] { samples }

    func record(_ price: Double, at date: Date = Date(), currency: String? = nil) {
        guard price > 0 else { return }
        if let currency, !currency.isEmpty {
            enforceCurrency(currency)
        }
        let now = date.timeIntervalSince1970
        if let last = samples.last, now - last.t < 45 {
            samples[samples.count - 1] = PriceSample(t: now, p: price)
        } else {
            samples.append(PriceSample(t: now, p: price))
        }
        trim(now: now)
        if now - lastSaved > 300 {
            lastSaved = now
            save()
        }
        onUpdate?(samples)
    }

    func needsSeed(now: Date = Date()) -> Bool {
        let current = now.timeIntervalSince1970
        guard let newest = samples.last else { return true }
        if current - newest.t > 600 { return true }
        if let oldest = samples.first, oldest.t > current - window + 1800 { return true }
        var previous: Double?
        for sample in samples {
            if let prev = previous, sample.t - prev > 1200 { return true }
            previous = sample.t
        }
        return false
    }

    /// Merge backfilled points with live ones, 5 minute buckets, live wins.
    func seed(_ points: [PriceSample]) {
        let cutoff = Date().timeIntervalSince1970 - window
        var buckets: [Int: PriceSample] = [:]
        for point in points where point.t >= cutoff {
            buckets[Int(point.t / 300)] = point
        }
        for sample in samples where sample.t >= cutoff {
            buckets[Int(sample.t / 300)] = sample
        }
        samples = buckets.values.sorted { $0.t < $1.t }
        trim(now: Date().timeIntervalSince1970)
        save()
        onUpdate?(samples)
    }

    /// Nearest price to a block's timestamp, within half an hour.
    func price(at timestamp: Double) -> Double? {
        guard !samples.isEmpty else { return nil }
        var best = samples[0]
        for sample in samples where abs(sample.t - timestamp) < abs(best.t - timestamp) {
            best = sample
        }
        return abs(best.t - timestamp) < 1800 ? best.p : nil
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

    private func enforceCurrency(_ currency: String) {
        let stored = UserDefaults.standard.string(forKey: currencyKey)
        guard stored != currency else { return }
        UserDefaults.standard.set(currency, forKey: currencyKey)
        if stored != nil {
            samples.removeAll()
        }
    }

    private func trim(now: Double) {
        let cutoff = now - window
        samples.removeAll { $0.t < cutoff }
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([PriceSample].self, from: data) else { return }
        samples = decoded.sorted { $0.t < $1.t }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(samples) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
