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

/// One row of the menu bar layout: which segment, and whether it is shown.
struct MenuEntry: Identifiable, Equatable {
    var segment: MenuSegment
    var isOn: Bool

    var id: String { segment.rawValue }
}

/// Order and visibility are stored in a single string,
/// "height:1,fee:1,change:0", so they cannot desync. Splitting them across a
/// separate order key plus seven booleans meant any re-render that rebuilt those
/// booleans could flip visibility without touching the order.
enum MenuLayout {
    static func encode(_ entries: [MenuEntry]) -> String {
        entries.map { $0.segment.rawValue + ":" + ($0.isOn ? "1" : "0") }.joined(separator: ",")
    }

    /// Unknown tokens are dropped and missing segments appended, so an upgrade or a
    /// hand-edited string can never hide a segment.
    static func decode(_ raw: String?, legacy: (MenuSegment) -> Bool) -> [MenuEntry] {
        var entries: [MenuEntry] = []
        var seen = Set<MenuSegment>()
        for token in (raw ?? "").split(separator: ",") {
            let parts = token.split(separator: ":")
            guard let name = parts.first,
                  let segment = MenuSegment(rawValue: String(name)),
                  !seen.contains(segment) else { continue }
            let on = parts.count > 1 ? parts[1] == "1" : true
            entries.append(MenuEntry(segment: segment, isOn: on))
            seen.insert(segment)
        }
        for segment in MenuSegment.allCases where !seen.contains(segment) {
            entries.append(MenuEntry(segment: segment, isOn: legacy(segment)))
        }
        return entries
    }
}

/// The values the menu bar label is composed from. Built by the status item and by
/// the settings preview, so both always agree with what is actually in the bar.
struct LabelPrefs {
    var showHeight: Bool { isEnabled(.height) }
    var showFee: Bool { isEnabled(.fee) }
    var showPrice: Bool { isEnabled(.price) }
    var showChange: Bool { isEnabled(.change) }
    var showHalving: Bool { isEnabled(.halving) }
    var showDifficulty: Bool { isEnabled(.difficulty) }
    var showMempool: Bool { isEnabled(.mempool) }
    var feeTier = "fastest"
    var feeDisplay = "fastest"
    var currency = "USD"
    var satsMode = false
    var entries: [MenuEntry] = [
        MenuEntry(segment: .height, isOn: true),
        MenuEntry(segment: .fee, isOn: true),
        MenuEntry(segment: .price, isOn: true),
        MenuEntry(segment: .halving, isOn: true),
        MenuEntry(segment: .change, isOn: false),
        MenuEntry(segment: .difficulty, isOn: false),
        MenuEntry(segment: .mempool, isOn: false)
    ]

    func isEnabled(_ segment: MenuSegment) -> Bool {
        entries.first(where: { $0.segment == segment })?.isOn ?? false
    }
}

extension LabelPrefs {
    /// Reads the registered defaults, so the status item and the panel preview
    /// are composed from the same values no matter who asks.
    static func current(_ defaults: UserDefaults = .standard) -> LabelPrefs {
        var prefs = LabelPrefs()
        prefs.entries = MenuLayout.decode(
            defaults.string(forKey: Prefs.menuLayout),
            legacy: { defaults.bool(forKey: $0.prefKey) }
        )
        prefs.feeTier = defaults.string(forKey: Prefs.feeTier) ?? "fastest"
        prefs.feeDisplay = defaults.string(forKey: Prefs.feeDisplay) ?? "fastest"
        prefs.currency = defaults.string(forKey: Prefs.currency) ?? "USD"
        prefs.satsMode = defaults.bool(forKey: Prefs.satsMode)
        return prefs
    }
}

enum LabelBuilder {
    static func text(store: StatsStore, prefs: LabelPrefs) -> String {
        var parts: [String] = []

        for entry in prefs.entries {
            guard entry.isOn else { continue }
            if let piece = render(entry.segment, store: store, prefs: prefs) {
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
            // Enabled but unknown shows a dash rather than nothing: a segment that
            // silently disappears looks like the switch is broken.
            guard let price = store.price else { return "\u{2014}" }
            guard let change = price.change24h else { return "\u{2014}" }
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
