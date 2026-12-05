import Foundation

/// The menu bar segments, in the order the user chose. The raw value is what gets
/// stored in the order string, so renaming a case would silently reset the order —
/// keep them stable.
enum MenuSegment: String, CaseIterable, Identifiable {
    case height
    case fee
    case price
    case change
    case halving
    case difficulty
    case mempool

    var id: String { rawValue }

    var title: String {
        switch self {
        case .height: return "Block height"
        case .fee: return "Fee rate"
        case .price: return "Price"
        case .change: return "24h change"
        case .halving: return "Halving"
        case .difficulty: return "Difficulty"
        case .mempool: return "Mempool"
        }
    }

    var prefKey: String {
        switch self {
        case .height: return Prefs.showHeight
        case .fee: return Prefs.showFee
        case .price: return Prefs.showPrice
        case .change: return Prefs.showChange
        case .halving: return Prefs.showHalving
        case .difficulty: return Prefs.showDifficulty
        case .mempool: return Prefs.showMempool
        }
    }

    static let defaultOrder: [MenuSegment] = [.height, .fee, .price, .halving, .change, .difficulty, .mempool]

    static func encode(_ list: [MenuSegment]) -> String {
        list.map { $0.rawValue }.joined(separator: ",")
    }

    /// Tolerates a stale or partial order string: unknown tokens are dropped and
    /// any segment missing from it is appended, so an upgrade can never hide a
    /// segment the user has switched on.
    static func ordered(from raw: String) -> [MenuSegment] {
        var seen = Set<MenuSegment>()
        var result: [MenuSegment] = []
        for token in raw.split(separator: ",") {
            guard let segment = MenuSegment(rawValue: String(token)), !seen.contains(segment) else { continue }
            result.append(segment)
            seen.insert(segment)
        }
        for segment in MenuSegment.allCases where !seen.contains(segment) {
            result.append(segment)
        }
        return result.isEmpty ? MenuSegment.defaultOrder : result
    }
}

/// The values the menu bar label is composed from. Built by the status item and by
/// the settings preview, so both always agree with what is actually in the bar.
struct LabelPrefs {
    var showHeight = true
    var showFee = true
    var showPrice = true
    var showChange = false
    var showHalving = true
    var showDifficulty = false
    var showMempool = false
    var feeTier = "fastest"
    var feeDisplay = "fastest"
    var currency = "USD"
    var satsMode = false
    var order: [MenuSegment] = MenuSegment.defaultOrder

    func isEnabled(_ segment: MenuSegment) -> Bool {
        switch segment {
        case .height: return showHeight
        case .fee: return showFee
        case .price: return showPrice
        case .change: return showChange
        case .halving: return showHalving
        case .difficulty: return showDifficulty
        case .mempool: return showMempool
        }
    }
}

extension LabelPrefs {
    /// Reads the registered defaults, so the status item and the panel preview
    /// are composed from the same values no matter who asks.
    static func current(_ defaults: UserDefaults = .standard) -> LabelPrefs {
        var prefs = LabelPrefs()
        prefs.showHeight = defaults.bool(forKey: Prefs.showHeight)
        prefs.showFee = defaults.bool(forKey: Prefs.showFee)
        prefs.showPrice = defaults.bool(forKey: Prefs.showPrice)
        prefs.showChange = defaults.bool(forKey: Prefs.showChange)
        prefs.showHalving = defaults.bool(forKey: Prefs.showHalving)
        prefs.showDifficulty = defaults.bool(forKey: Prefs.showDifficulty)
        prefs.showMempool = defaults.bool(forKey: Prefs.showMempool)
        prefs.feeTier = defaults.string(forKey: Prefs.feeTier) ?? "fastest"
        prefs.feeDisplay = defaults.string(forKey: Prefs.feeDisplay) ?? "fastest"
        prefs.currency = defaults.string(forKey: Prefs.currency) ?? "USD"
        prefs.satsMode = defaults.bool(forKey: Prefs.satsMode)
        prefs.order = MenuSegment.ordered(from: defaults.string(forKey: Prefs.menuOrder) ?? "")
        return prefs
    }
}

enum LabelBuilder {
    static func text(store: StatsStore, prefs: LabelPrefs) -> String {
        var parts: [String] = []

        for segment in prefs.order {
            guard prefs.isEnabled(segment) else { continue }
            if let piece = render(segment, store: store, prefs: prefs) {
                parts.append(piece)
            }
        }

        if parts.isEmpty {
            return "\u{20BF}"
        }
        return parts.joined(separator: "  \u{00B7}  ")
    }

    /// Nil means "on, but there is no value yet" — the segment is skipped rather
    /// than showing a dash in the bar.
    private static func render(_ segment: MenuSegment, store: StatsStore, prefs: LabelPrefs) -> String? {
        switch segment {
        case .height:
            guard let block = store.block else { return nil }
            return Fmt.grouped(block.height)

        case .fee:
            guard let fees = store.fees else { return nil }
            return Bitcoin.feeLabel(fees, tier: prefs.feeTier, display: prefs.feeDisplay)

        case .price:
            guard let price = store.price else { return nil }
            if prefs.satsMode {
                return Fmt.satsPerFiat(price.fiatPerBtc, currency: price.currency)
            }
            return Fmt.fiatValue(price.fiatPerBtc, currency: price.currency)

        case .change:
            guard let price = store.price, let change = price.change24h else { return nil }
            return Fmt.percent(change)

        case .halving:
            guard let block = store.block else { return nil }
            return "H \(Bitcoin.halving(next: block.height).daysLeft)d"

        case .difficulty:
            guard let difficulty = store.difficulty else { return nil }
            return "Diff " + Fmt.signedPercent(difficulty.difficultyChange)

        case .mempool:
            guard let mempool = store.mempool else { return nil }
            return Fmt.compact(mempool.count) + " tx"
        }
    }
}
