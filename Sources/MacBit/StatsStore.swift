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

/// Which endpoints a refresh is allowed to hit.
struct Needs {
    var block = true
    var fees = true
    var mempool = true
    var difficulty = true
    var price = true

    static let all = Needs()

    /// Only what the menu bar actually shows. Block height drives both the height
    /// and the halving segments, so it stays; the rest are skipped until something
    /// is displaying them. An open panel asks for everything.
    static func forMenuBar(_ prefs: LabelPrefs) -> Needs {
        Needs(
            block: prefs.showHeight || prefs.showHalving,
            fees: prefs.showFee,
            mempool: prefs.showMempool,
            difficulty: prefs.showDifficulty,
            price: prefs.showPrice || prefs.showChange
        )
    }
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
    private var lastFullFetch: Date?
    private var paused = false
    private var lastHeight: Int?
    private var lastDifficulty: Double?

    init() {
        DispatchQueue.main.async { [weak self] in
            self?.start()
        }
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        guard !paused else { return }
        timer?.invalidate()
        let created = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(created, forMode: .common)
        timer = created
        tick()
    }

    /// Screen asleep or session locked: stop the heartbeat entirely.
    func pause() {
        paused = true
        timer?.invalidate()
        timer = nil
    }

    func resume() {
        guard paused else { return }
        paused = false
        start()
    }

    private var refreshInterval: TimeInterval {
        let raw = UserDefaults.standard.integer(forKey: Prefs.refreshSeconds)
        return TimeInterval(raw > 0 ? raw : 60)
    }

    func tick() {
        if let last = lastAttempt, Date().timeIntervalSince(last) < refreshInterval { return }
        refresh(scope: .needed)
    }

    /// Called when a panel opens: the panel shows every field, so a stale number
    /// is never what the user sees.
    func refreshIfStale() {
        if let last = lastFullFetch, Date().timeIntervalSince(last) < refreshInterval { return }
        refresh(scope: .all)
    }

    func refresh(scope: FetchScope = .all) {
        guard !isLoading else { return }
        isLoading = true
        lastAttempt = Date()
        let currency = UserDefaults.standard.string(forKey: Prefs.currency) ?? "USD"
        let needs: Needs
        switch scope {
        case .all:
            needs = .all
        case .needed:
            needs = Needs.forMenuBar(LabelPrefs.current())
        }

        Task {
            let snapshot = await StatsStore.buildSnapshot(currency: currency, needs: needs)
            await MainActor.run {
                self.apply(snapshot)
                self.isLoading = false
                if scope == .all && snapshot.failures.isEmpty {
                    self.lastFullFetch = Date()
                }
            }
        }
    }

    private func apply(_ snapshot: Snapshot) {
        if let block = snapshot.block {
            evaluateAlerts(block)
            self.block = block
        }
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

    /// Notifications are edge-triggered: a block only alerts when the height goes
    /// up, and a difficulty change only when two consecutive blocks disagree. The
    /// first block after launch never alerts — there is nothing to compare to, and
    /// a launch notification would be noise.
    private func evaluateAlerts(_ block: BlockSummary) {
        let defaults = UserDefaults.standard
        let wantsBlock = defaults.bool(forKey: Prefs.notifyNewBlock)
        let wantsDifficulty = defaults.bool(forKey: Prefs.notifyDifficulty)

        if let previous = lastHeight, block.height > previous, wantsBlock {
            let count = Fmt.grouped(block.tx_count)
            Alerts.shared.post(
                title: "Block \(Fmt.grouped(block.height))",
                body: "\(count) transactions confirmed."
            )
        }

        if let previous = lastDifficulty, previous > 0, let current = block.difficulty {
            let change = (current / previous - 1) * 100
            if abs(change) > 0.0001, wantsDifficulty {
                Alerts.shared.post(
                    title: "Difficulty \(Fmt.signedPercent(change))",
                    body: "Retarget applied at block \(Fmt.grouped(block.height))."
                )
            }
        }

        lastHeight = block.height
        if let difficulty = block.difficulty {
            lastDifficulty = difficulty
        }
    }

    private static func buildSnapshot(currency: String, needs: Needs) async -> Snapshot {
        var snapshot = Snapshot()

        if needs.block {
            do {
                snapshot.block = try await API.recentBlock()
            } catch {
                snapshot.failures.append("block")
            }
        }

        if needs.fees {
            do {
                snapshot.fees = try await API.recommendedFees()
            } catch {
                snapshot.failures.append("fees")
            }
        }

        if needs.mempool {
            do {
                snapshot.mempool = try await API.mempool()
            } catch {
                snapshot.failures.append("mempool")
            }
        }

        if needs.difficulty {
            do {
                snapshot.difficulty = try await API.difficultyAdjustment()
            } catch {
                snapshot.failures.append("difficulty")
            }
        }

        if needs.price {
            do {
                snapshot.price = try await API.price(currency: currency)
            } catch {
                snapshot.failures.append("price")
            }
        }

        return snapshot
    }
}

enum FetchScope: Equatable {
    case needed
    case all
}
