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

    /// Only what the menu bar actually shows — plus anything an alert needs, so a
    /// fee alert keeps working with the fee segment switched off.
    static func forMenuBar(_ prefs: LabelPrefs, defaults: UserDefaults = .standard) -> Needs {
        Needs(
            block: prefs.showHeight || prefs.showHalving
                || defaults.bool(forKey: Prefs.notifyNewBlock)
                || defaults.bool(forKey: Prefs.notifyDifficulty),
            fees: prefs.showFee
                || defaults.bool(forKey: Prefs.feeDropAlert)
                || defaults.bool(forKey: Prefs.highFeeAlert),
            mempool: prefs.showMempool,
            difficulty: prefs.showDifficulty,
            price: prefs.showPrice || prefs.showChange
                || defaults.bool(forKey: Prefs.priceMoveAlert)
                || defaults.bool(forKey: Prefs.priceAboveAlert)
                || defaults.bool(forKey: Prefs.priceBelowAlert)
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
    @Published private(set) var mining: MiningStats?
    @Published private(set) var fearGreed: [FngPoint] = []
    @Published private(set) var price: PriceSnapshot?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isLoading = false
    /// Fee-rate series for the notch chart, mirrored from FeeHistory.
    @Published private(set) var feeSamples: [FeeSample] = []
    /// Price series for the notch chart, mirrored from PriceHistory.
    /// "cheap / normal / dear" for the live rate, against the past week.
    @Published private(set) var feeContext: FeeContext?
    private var weeklyFees: [Double] = []
    private var lastWeekFetch: Date?

    @Published private(set) var priceSamples: [PriceSample] = []
    /// Blocks found in the window, dotted onto the price line.
    @Published private(set) var blockMarkers: [BlockMarker] = []

    private var timer: Timer?
    private var lastAttempt: Date?
    private var lastFullFetch: Date?
    private var paused = false
    private var lastHeight: Int?
    private var lastDifficulty: Double?
    private var lastHashrateFetch: Date?
    private var lastFngFetch: Date?
    private let priceHistory = PriceHistory()
    private let feeHistory = FeeHistory()
    private let blockStore = BlockMarkers()
    private var lastPriceAlertAt: Date?
    private var lastHistorySync: Date?
    private var lastAboveFire: Date?
    private var lastBelowFire: Date?
    /// Edge triggers: a target fires once on the crossing and re-arms only after the
    /// price comes back to the other side.
    private var aboveArmed = true
    private var belowArmed = true
    private var feeDropFired = false
    private var highFeeFired = false

    init() {
        feeHistory.onUpdate = { [weak self] samples in
            DispatchQueue.main.async {
                self?.feeSamples = samples
            }
        }
        priceHistory.onUpdate = { [weak self] samples in
            DispatchQueue.main.async { self?.priceSamples = samples }
        }
        blockStore.onUpdate = { [weak self] markers in
            DispatchQueue.main.async { self?.blockMarkers = markers }
        }
        feeHistory.onPoints = { [weak self] points in
            DispatchQueue.main.async {
                guard let self, self.blockStore.needsSeed() else { return }
                self.blockStore.seed(points.map { (height: $0.avgHeight, t: $0.timestamp) })
            }
        }
        feeSamples = feeHistory.samples
        priceSamples = priceHistory.series
        blockMarkers = blockStore.markers
        feeHistory.backfillIfNeeded()
        backfillPriceIfNeeded()
        seedBlockMarkersIfNeeded()

        DispatchQueue.main.async { [weak self] in
            self?.start()
        }
    }

    deinit {
        timer?.invalidate()
    }

    /// Block markers are seeded from their own request rather than piggybacking on
    /// the fee backfill: the fee history only refetches when *its* samples are thin,
    /// so after the app had been closed the markers could stay partial and the
    /// blocks-in-window counter would undercount.
    private func seedBlockMarkersIfNeeded() {
        guard blockStore.needsSeed() else { return }
        Task { [weak self] in
            let points = (try? await API.feeRateHistory()) ?? []
            guard !points.isEmpty else { return }
            await MainActor.run {
                self?.blockStore.seed(points.map { (height: $0.avgHeight, t: $0.timestamp) })
            }
        }
    }

    /// CoinGecko's five minute range history, only when the window has a hole.
    private func backfillPriceIfNeeded(force: Bool = false) {
        if !force { guard priceHistory.needsSeed() else { return } }
        let currency = UserDefaults.standard.string(forKey: Prefs.currency) ?? "USD"
        Task { [weak self] in
            let points = (try? await API.priceRange(currency: currency)) ?? []
            guard !points.isEmpty else { return }
            await MainActor.run {
                self?.priceHistory.seed(points)
            }
        }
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
        refreshWeeklyFeesIfNeeded()
        syncHistory()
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
        syncHistory(force: true)
    }

    /// Keep the two four hour charts honest: whenever the window has a hole — after
    /// sleep, after the network came back, after a long pause — refill it from
    /// mempool.space and CoinGecko instead of drawing a straight line through time
    /// the app did not see. Self throttled so a dead network costs one try per five
    /// minutes, not one per refresh.
    func syncHistory(force: Bool = false) {
        if !force, let last = lastHistorySync, Date().timeIntervalSince(last) < 300 { return }
        let now = Date()
        let needsPrice = priceHistory.needsSeed(now: now)
        let needsFee = feeHistory.needsSync(now: now)
        guard force || needsPrice || needsFee else { return }
        lastHistorySync = now
        if force || needsPrice { backfillPriceIfNeeded(force: true) }
        if force || needsFee { feeHistory.resync(force: true) }
        seedBlockMarkersIfNeeded()
    }

    private var refreshInterval: TimeInterval {
        let raw = UserDefaults.standard.integer(forKey: Prefs.refreshSeconds)
        return TimeInterval(raw > 0 ? raw : 60)
    }

    func tick() {
        refreshHashrateIfNeeded()
        refreshFearGreedIfNeeded()
        if let last = lastAttempt, Date().timeIntervalSince(last) < refreshInterval { return }
        refresh(scope: .needed)
    }

    /// Daily index, hourly fetch: the number cannot move more often than the source
    /// publishes it, and the fourteen day history is the part worth drawing.
    func refreshFearGreedIfNeeded(force: Bool = false) {
        if !force, let last = lastFngFetch, Date().timeIntervalSince(last) < 3600 { return }
        lastFngFetch = Date()
        Task { [weak self] in
            let points = (try? await API.fearGreed()) ?? []
            guard !points.isEmpty else { return }
            await MainActor.run { self?.fearGreed = points }
        }
    }

    /// Hashrate and network difficulty move per retarget, not per second, and the
    /// payload is ~100 KB, so it is fetched on a fifteen minute clock of its own
    /// rather than riding the sixty second refresh.
    func refreshHashrateIfNeeded(force: Bool = false) {
        if !force, let last = lastHashrateFetch, Date().timeIntervalSince(last) < 900 { return }
        lastHashrateFetch = Date()
        Task { [weak self] in
            let stats = try? await API.miningStats()
            await MainActor.run { if let stats { self?.mining = stats } }
        }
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
        // Price first: the new-block notification quotes the price at the block,
        // and a stale or nil price would drop it from the title.
        if let price = snapshot.price {
            let resolved = resolveChange(price)
            evaluatePriceAlert(resolved)
            self.price = resolved
        }
        if let block = snapshot.block {
            evaluateAlerts(block)
            blockStore.record(height: block.height, at: block.timestamp)
            self.block = block
        }
        if let fees = snapshot.fees {
            evaluateFeeAlerts(fees)
            feeHistory.record(fees.fastest)
            self.fees = fees
            feeContext = Bitcoin.feeContext(current: fees.fastest, week: weeklyFees)
        }
        if let mempool = snapshot.mempool { self.mempool = mempool }
        if let difficulty = snapshot.difficulty { self.difficulty = difficulty }

        if snapshot.failures.isEmpty {
            lastError = nil
            lastUpdated = Date()
            syncHistory()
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
            var title = "Block " + Fmt.grouped(block.height)
            if let price = self.price {
                title += " (" + Fmt.fiatValue(price.fiatPerBtc, currency: price.currency) + ")"
            }
            var body = "\(Fmt.grouped(block.tx_count)) transactions"
            if let pool = block.extras?.pool?.name { body += " \u{00B7} " + pool }
            Alerts.shared.post(title: title, body: body)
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

    /// Price alerts compare against a sample from an hour ago and are rate limited
    /// to one per 30 minutes, so a fast market cannot turn into a stream of
    /// notifications.
    private func evaluatePriceAlert(_ price: PriceSnapshot) {
        priceHistory.record(price.fiatPerBtc, currency: price.currency)

        let defaults = UserDefaults.standard
        evaluatePriceTargets(price, defaults: defaults)

        guard defaults.bool(forKey: Prefs.priceMoveAlert) else { return }
        let threshold = defaults.double(forKey: Prefs.priceMovePercent)
        guard threshold > 0, let change = priceHistory.changePerHour() else { return }
        guard abs(change) >= threshold else { return }

        if let last = lastPriceAlertAt, Date().timeIntervalSince(last) < 1800 { return }
        lastPriceAlertAt = Date()

        let arrow = change >= 0 ? "\u{25B2}" : "\u{25BC}"
        let move = String(format: "%.1f", abs(change))
        Alerts.shared.post(
            title: "BTC \(arrow) \(move)% in 1 hour",
            body: Fmt.fiatValue(price.fiatPerBtc, currency: price.currency)
                + " \u{00B7} " + Fmt.satsPerFiat(price.fiatPerBtc, currency: price.currency)
        )
    }

    /// Both fee alerts are edge-triggered: fire on the crossing, then stay quiet
    /// until the condition clears, so a market parked on the threshold alerts once
    /// instead of every refresh.
    /// Keep the 24h change on screen. When CoinGecko rate limits, the fallback feed
    /// carries no 24h figure at all — remembering the last good one is better than
    /// letting a switched-on segment disappear without explanation.
    private func resolveChange(_ price: PriceSnapshot) -> PriceSnapshot {
        let defaults = UserDefaults.standard
        let key = "lastGoodChange_" + price.currency
        if let change = price.change24h {
            defaults.set(change, forKey: key)
            defaults.set(Date(), forKey: key + "_at")
            return price
        }
        guard let stamp = defaults.object(forKey: key + "_at") as? Date,
              Date().timeIntervalSince(stamp) < 6 * 3600,
              defaults.object(forKey: key) != nil else { return price }
        return PriceSnapshot(
            fiatPerBtc: price.fiatPerBtc,
            change24h: defaults.double(forKey: key),
            currency: price.currency,
            source: price.source
        )
    }

    private func evaluatePriceTargets(_ price: PriceSnapshot, defaults: UserDefaults) {
        let value = price.fiatPerBtc
        let cooldown = max(defaults.double(forKey: Prefs.alertCooldown), 0) * 60

        if defaults.bool(forKey: Prefs.priceAboveAlert) {
            let target = defaults.double(forKey: Prefs.priceAboveTarget)
            if target > 0 {
                if value >= target {
                    if aboveArmed, cooled(lastAboveFire, cooldown) {
                        lastAboveFire = Date()
                        Alerts.shared.post(
                            title: "BTC above " + Fmt.fiatValue(target, currency: price.currency),
                            body: Fmt.fiatValue(value, currency: price.currency)
                        )
                    }
                    aboveArmed = false
                } else {
                    aboveArmed = true
                }
            }
        }

        if defaults.bool(forKey: Prefs.priceBelowAlert) {
            let target = defaults.double(forKey: Prefs.priceBelowTarget)
            if target > 0 {
                if value <= target {
                    if belowArmed, cooled(lastBelowFire, cooldown) {
                        lastBelowFire = Date()
                        Alerts.shared.post(
                            title: "BTC below " + Fmt.fiatValue(target, currency: price.currency),
                            body: Fmt.fiatValue(value, currency: price.currency)
                        )
                    }
                    belowArmed = false
                } else {
                    belowArmed = true
                }
            }
        }
    }

    private func cooled(_ last: Date?, _ seconds: Double) -> Bool {
        guard let last else { return true }
        return Date().timeIntervalSince(last) >= seconds
    }

    /// The week of medians behind the context label. One request per hour at most,
    /// skipped entirely when the feature is off.
    func refreshWeeklyFeesIfNeeded(force: Bool = false) {
        guard UserDefaults.standard.bool(forKey: Prefs.feeContextOn) else {
            weeklyFees = []
            feeContext = nil
            return
        }
        if !force, let last = lastWeekFetch, Date().timeIntervalSince(last) < 3600 { return }
        lastWeekFetch = Date()
        Task {
            guard let week = try? await API.weeklyFeeMedians(), !week.isEmpty else { return }
            await MainActor.run {
                self.weeklyFees = week
                if let fees = self.fees {
                    self.feeContext = Bitcoin.feeContext(current: fees.fastest, week: week)
                }
            }
        }
    }

    private func evaluateFeeAlerts(_ fees: FeeEstimates) {
        let defaults = UserDefaults.standard

        if defaults.bool(forKey: Prefs.feeDropAlert) {
            let target = max(1, defaults.integer(forKey: Prefs.feeDropTarget))
            if fees.fastest <= Double(target) {
                if !feeDropFired {
                    feeDropFired = true
                    Alerts.shared.post(
                        title: "Fees down to " + Bitcoin.feeRate(fees.fastest) + " sat/vB",
                        body: "At or below your \(target) sat/vB target \u{2014} time to send."
                    )
                }
            } else {
                feeDropFired = false
            }
        }

        if defaults.bool(forKey: Prefs.highFeeAlert) {
            let threshold = max(1, defaults.integer(forKey: Prefs.highFeeThreshold))
            if fees.fastest >= Double(threshold) {
                if !highFeeFired {
                    highFeeFired = true
                    Alerts.shared.post(
                        title: "Fee market hot: " + Bitcoin.feeRate(fees.fastest) + " sat/vB",
                        body: "Above your \(threshold) sat/vB threshold."
                    )
                }
            } else {
                highFeeFired = false
            }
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
