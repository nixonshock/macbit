import Foundation
import Combine

struct Snapshot {
    var block: BlockSummary? = nil
    var fees: FeeEstimates? = nil
    var mempool: MempoolStats? = nil
    var difficulty: DifficultyAdjustment? = nil
    var price: PriceSnapshot? = nil
    var failures: [String] = []
}

/// One store for the whole app. A 5 second heartbeat checks whether the user's
/// chosen refresh interval has elapsed, so changing the interval takes effect
/// immediately without restarting the timer.
final class StatsStore: ObservableObject {
    @Published private(set) var block: BlockSummary?
    @Published private(set) var fees: FeeEstimates?
    @Published private(set) var mempool: MempoolStats?
    @Published private(set) var difficulty: DifficultyAdjustment?
    @Published private(set) var price: PriceSnapshot?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isLoading = false

    private var timer: Timer?
    private var lastAttempt: Date?

    init() {
        DispatchQueue.main.async { [weak self] in
            self?.start()
        }
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        timer?.invalidate()
        let created = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(created, forMode: .common)
        timer = created
        tick()
    }

    private var refreshInterval: TimeInterval {
        let raw = UserDefaults.standard.integer(forKey: Prefs.refreshSeconds)
        return TimeInterval(raw > 0 ? raw : 60)
    }

    func tick() {
        if let last = lastAttempt, Date().timeIntervalSince(last) < refreshInterval { return }
        refresh()
    }

    /// Called when the panel opens so a stale number is never what the user sees.
    func refreshIfStale() {
        if let last = lastAttempt, Date().timeIntervalSince(last) < refreshInterval { return }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        lastAttempt = Date()
        let currency = UserDefaults.standard.string(forKey: Prefs.currency) ?? "USD"

        Task {
            let snapshot = await StatsStore.buildSnapshot(currency: currency)
            await MainActor.run {
                self.apply(snapshot)
                self.isLoading = false
            }
        }
    }

    private func apply(_ snapshot: Snapshot) {
        if let block = snapshot.block { self.block = block }
        if let fees = snapshot.fees { self.fees = fees }
        if let mempool = snapshot.mempool { self.mempool = mempool }
        if let difficulty = snapshot.difficulty { self.difficulty = difficulty }
        if let price = snapshot.price { self.price = price }

        if snapshot.failures.isEmpty {
            lastError = nil
            lastUpdated = Date()
        } else {
            lastError = "Couldn't update: " + snapshot.failures.joined(separator: ", ")
        }
    }

    private static func buildSnapshot(currency: String) async -> Snapshot {
        var snapshot = Snapshot()

        do {
            snapshot.block = try await API.recentBlock()
        } catch {
            snapshot.failures.append("block")
        }

        do {
            snapshot.fees = try await API.recommendedFees()
        } catch {
            snapshot.failures.append("fees")
        }

        do {
            snapshot.mempool = try await API.mempool()
        } catch {
            snapshot.failures.append("mempool")
        }

        do {
            snapshot.difficulty = try await API.difficultyAdjustment()
        } catch {
            snapshot.failures.append("difficulty")
        }

        do {
            snapshot.price = try await API.price(currency: currency)
        } catch {
            snapshot.failures.append("price")
        }

        return snapshot
    }
}
