import Foundation

struct FeeSample: Codable {
    var t: Double
    var fee: Double
}

/// Rolling 4 hour window of fee rates. Live samples come from each refresh; when
/// the app has been closed, the window is backfilled from mempool.space's
/// per-block fee-rate series (one point every ~10 minutes), so the chart is never
/// empty after a cold start. Anything older than four hours is purged on every
/// write.
final class FeeHistory {
    private(set) var samples: [FeeSample] = []
    private var lastSave: Double = 0
    private var backfilling = false

    /// Bumped when the unit of a stored sample changed: the first version mixed
    /// avgFee_90 backfill with median live points, which put a step in the chart.
    private let key = "feeSamplesMedian"
    private let window: TimeInterval = 4 * 60 * 60
    private let maxSamples = 600

    /// Called whenever the series changes, on the main thread.
    var onUpdate: (([FeeSample]) -> Void)?

    /// Raw backfill points, so the block markers can reuse this one request
    /// instead of hitting the same endpoint twice.
    var onPoints: (([FeeRatePoint]) -> Void)?

    init() {
        load()
        purge()
    }

    var values: [Double] {
        samples.map { $0.fee }
    }

    // MARK: - Recording

    func record(_ fee: Double, at date: Date = Date()) {
        guard fee >= 0 else { return }
        let now = date.timeIntervalSince1970
        if let last = samples.last, now - last.t < 45 {
            samples[samples.count - 1] = FeeSample(t: now, fee: fee)
        } else {
            samples.append(FeeSample(t: now, fee: fee))
        }
        purge(now: now)
        if now - lastSave > 300 {
            lastSave = now
            save()
        }
        onUpdate?(samples)
    }

    private func purge(now: Double = Date().timeIntervalSince1970) {
        let cutoff = now - window
        let before = samples.count
        samples.removeAll { $0.t < cutoff }
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }
        if samples.count != before {
            onUpdate?(samples)
        }
    }

    // MARK: - Backfill

    /// True when the stored window cannot be trusted to draw four hours: empty,
    /// stale, too short, or with a hole where the Mac was asleep or offline.
    func needsSync(now: Date = Date()) -> Bool {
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

    /// Fetch and merge whenever the window has a hole — after sleep, after a network
    /// drop, or on a cold start. Cheap enough to retry every few minutes.
    func resync(force: Bool = false) {
        if !force, !needsSync() { return }
        guard !backfilling else { return }
        backfilling = true

        Task {
            let points = (try? await API.feeRateHistory()) ?? []
            await MainActor.run {
                self.backfilling = false
                guard !points.isEmpty else { return }
                self.seed(points, now: Date())
                self.onPoints?(points)
            }
        }
    }

    func backfillIfNeeded() {
        resync()
    }

    /// Merge: bucket both sets to 5 minute slots so live and backfilled points do
    /// not double up, and let live samples win inside their bucket.
    private func seed(_ points: [FeeRatePoint], now: Date) {
        let cutoff = now.timeIntervalSince1970 - window
        var buckets: [Int: FeeSample] = [:]

        for point in points where point.timestamp >= cutoff {
            buckets[Int(point.timestamp / 300)] = FeeSample(t: point.timestamp, fee: point.avgFee_50)
        }
        for sample in samples where sample.t >= cutoff {
            buckets[Int(sample.t / 300)] = sample
        }

        samples = buckets.values.sorted { $0.t < $1.t }
        purge()
        save()
        onUpdate?(samples)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([FeeSample].self, from: data) else { return }
        samples = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(samples) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
