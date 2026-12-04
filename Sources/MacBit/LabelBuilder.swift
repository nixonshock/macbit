import Foundation

/// The values the menu bar label is composed from. Built by the label view and by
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
    var currency = "USD"
    var satsMode = false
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
        prefs.currency = defaults.string(forKey: Prefs.currency) ?? "USD"
        prefs.satsMode = defaults.bool(forKey: Prefs.satsMode)
        return prefs
    }
}

enum LabelBuilder {
    static func text(store: StatsStore, prefs: LabelPrefs) -> String {
        var parts: [String] = []

        if prefs.showHeight, let block = store.block {
            parts.append(Fmt.grouped(block.height))
        }

        if prefs.showFee, let fees = store.fees {
            parts.append("\(Bitcoin.tier(fees, prefs.feeTier)) sat/vB")
        }

        if prefs.showPrice, let price = store.price {
            if prefs.satsMode {
                parts.append(Fmt.satsPerFiat(price.fiatPerBtc, currency: price.currency))
            } else {
                parts.append(Fmt.fiatValue(price.fiatPerBtc, currency: price.currency))
            }
        }

        if prefs.showChange, let price = store.price, let change = price.change24h {
            parts.append(Fmt.percent(change))
        }

        if prefs.showHalving, let block = store.block {
            let halving = Bitcoin.halving(next: block.height)
            parts.append("H \(halving.daysLeft)d")
        }

        if prefs.showDifficulty, let difficulty = store.difficulty {
            parts.append("Diff " + Fmt.signedPercent(difficulty.difficultyChange))
        }

        if prefs.showMempool, let mempool = store.mempool {
            parts.append(Fmt.compact(mempool.count) + " tx")
        }

        if parts.isEmpty {
            return "\u{20BF}"
        }
        return parts.joined(separator: "  \u{00B7}  ")
    }
}
