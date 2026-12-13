import Foundation
import SwiftUI

// MARK: - Network payloads

/// Fee rates from mempool.space. The headline numbers come from its own projected
/// blocks (`/api/v1/fees/mempool-blocks`, `medianFee` per block) because that is
/// what the site displays; `fees/recommended` only supplies the economy floor and
/// a fallback. Rates are kept as doubles: a quiet mempool sits under 1 sat/vB and
/// rounding that to an integer is what made the app disagree with the site.
struct FeeEstimates {
    let fastest: Double
    let halfHour: Double
    let hour: Double
    let economy: Double

    var fastestFee: Int { Int(max(fastest, 1).rounded()) }
    var halfHourFee: Int { Int(max(halfHour, 1).rounded()) }
    var hourFee: Int { Int(max(hour, 1).rounded()) }
    var economyFee: Int { Int(max(economy, 1).rounded()) }
}

/// One entry of mempool.space's projected block list.
struct ProjectedBlock: Decodable {
    let medianFee: Double
    let nTx: Int
    let blockVSize: Double
}

/// mempool.space's priority ladder, used for the economy floor.
struct RecommendedFees: Decodable {
    let fastestFee: Int
    let halfHourFee: Int
    let hourFee: Int
    let economyFee: Int
    let minimumFee: Int
}

struct MempoolStats: Decodable {
    let count: Int
    let vsize: Double
}

/// One block's median fee from the past week. Only the median is kept: the week is
/// used to answer "is today's rate cheap or dear", not to draw anything.
struct FeeWeekPoint: Decodable {
    let avgFee_50: Double
}

/// Where the live rate sits inside the past week.
struct FeeContext {
    let percentile: Double

    var label: String {
        if percentile < 25 { return "cheap" }
        if percentile > 80 { return "dear" }
        return "normal"
    }
}

struct FeeRatePoint: Decodable {
    let timestamp: Double
    /// Median fee of the block. This is the historical twin of the live rate (also a
    /// median), so backfilled and live points sit on the same scale. avgFee_90 was
    /// the wrong twin: it read ~3-10x higher and put a step in the chart where the
    /// two halves met.
    let avgFee_50: Double
    let avgFee_90: Double
    /// Height of the block this point describes — reused as the block timeline so
    /// the fee backfill and the price chart's block markers cost one request.
    let avgHeight: Int
}

/// A block found inside the chart window, used to dot the price line.
struct BlockMarker: Codable {
    var height: Int
    var t: Double
}

struct DifficultyAdjustment: Decodable {
    let progressPercent: Double
    let difficultyChange: Double
    let remainingBlocks: Int
    let estimatedRetargetDate: Double
}

/// One day of alternative.me's Fear & Greed index. Values arrive as strings, which
/// is the API's habit rather than a choice of ours.
struct FngPoint: Identifiable, Equatable {
    let value: Int
    let label: String
    let date: Date

    var id: Double { date.timeIntervalSince1970 }

    /// The five bands the index publishes, as a colour. Red through green is the
    /// scale's own convention, so it is kept even though the app is otherwise
    /// colour-sparing: this is the one number where the colour is the answer.
    var color: Color {
        switch value {
        case ..<25: return Color(red: 0.85, green: 0.26, blue: 0.24)
        case ..<45: return Color(red: 0.93, green: 0.51, blue: 0.20)
        case ..<55: return Color(red: 0.85, green: 0.75, blue: 0.25)
        case ..<75: return Color(red: 0.42, green: 0.75, blue: 0.35)
        default: return Color(red: 0.20, green: 0.68, blue: 0.40)
        }
    }
}

struct FngResponse: Decodable {
    struct Entry: Decodable {
        let value: String
        let value_classification: String
        let timestamp: String
    }

    let data: [Entry]

    /// Newest last, which is the order a chart is drawn in.
    var points: [FngPoint] {
        data.compactMap { entry in
            guard let value = Int(entry.value), let stamp = Double(entry.timestamp) else { return nil }
            return FngPoint(
                value: value,
                label: entry.value_classification,
                date: Date(timeIntervalSince1970: stamp)
            )
        }
        .sorted { $0.date < $1.date }
    }
}

/// The miner that found a block, when mempool.space knows it.
struct BlockPool: Decodable {
    let name: String
}

struct BlockExtras: Decodable {
    let pool: BlockPool?
}

/// `/v1/mining/hashrate/3d` — network hashrate in H/s and the difficulty in force.
/// Only fetched every fifteen minutes: the figures move per retarget, not per second.
struct MiningStats: Decodable {
    let currentHashrate: Double
    let currentDifficulty: Double

    /// Exahashes per second, which is how the network is discussed.
    var exahashes: Double { currentHashrate / 1e18 }
}

struct BlockSummary: Decodable {
    let height: Int
    let timestamp: Double
    let tx_count: Int
    let extras: BlockExtras?
    /// Changed only by a retarget, which is how a difficulty adjustment is
    /// detected: two consecutive blocks with different difficulty.
    let difficulty: Double?

    var minedAt: Date { Date(timeIntervalSince1970: timestamp) }
}

struct PriceSnapshot {
    let fiatPerBtc: Double
    let change24h: Double?
    let currency: String
    let source: String
}

// MARK: - Derived values

struct HalvingInfo {
    let blockHeight: Int
    let blocksLeft: Int
    let daysLeft: Int
    let estimatedDate: Date
}

enum Bitcoin {
    static let blockIntervalSeconds: Double = 600

    /// Next halving is the next multiple of 210,000 blocks. Dates come from the
    /// remaining block count at the protocol's 10 minute target, so the estimate
    /// drifts with hashrate only as fast as the retargets allow.
    static func halving(next height: Int, now: Date = Date()) -> HalvingInfo {
        let interval = 210_000
        let nextHeight = (height / interval + 1) * interval
        let left = max(0, nextHeight - height)
        let seconds = Double(left) * blockIntervalSeconds
        return HalvingInfo(
            blockHeight: nextHeight,
            blocksLeft: left,
            daysLeft: Int((seconds / 86_400).rounded()),
            estimatedDate: now.addingTimeInterval(seconds)
        )
    }

    /// One string for both the menu bar and the notch: either the chosen tier, or
    /// the three mempool.space priorities in low → high order.
    /// Prints a rate the way mempool.space does: whole satoshis once it rounds to
    /// one, one decimal below that.
    /// Percentile of `current` among a week of per-block medians. Nil until there
    /// are enough samples to mean anything.
    static func feeContext(current: Double, week: [Double]) -> FeeContext? {
        let sorted = week.filter { $0 > 0 }.sorted()
        guard sorted.count >= 24 else { return nil }
        let below = sorted.filter { $0 < current }.count
        return FeeContext(percentile: Double(below) / Double(sorted.count) * 100)
    }

    static func feeRate(_ value: Double) -> String {
        let clamped = max(value, 0)
        if clamped >= 10 || abs(clamped - clamped.rounded()) < 0.05 {
            return String(Int(clamped.rounded()))
        }
        return String(format: "%.1f", clamped)
    }

    static func feeLabel(_ fees: FeeEstimates, tier: String, display: String) -> String {
        if display == "all" {
            return "L\(feeRate(fees.hour)) M\(feeRate(fees.halfHour)) H\(feeRate(fees.fastest)) \u{00B7} sat/vB"
        }
        return feeRate(tierValue(fees, tier)) + " sat/vB"
    }

    static func tierValue(_ fees: FeeEstimates, _ tier: String) -> Double {
        switch tier {
        case "halfHour": return fees.halfHour
        case "hour": return fees.hour
        case "economy": return fees.economy
        default: return fees.fastest
        }
    }
}

// MARK: - Currencies

enum Currencies {
    static let codes = ["USD", "EUR", "GBP", "JPY", "MYR", "SGD", "AUD", "CAD", "CHF"]

    static func symbol(_ code: String) -> String {
        switch code {
        case "USD": return "$"
        case "EUR": return "\u{20AC}"
        case "GBP": return "\u{00A3}"
        case "JPY": return "\u{00A5}"
        case "MYR": return "RM "
        case "SGD": return "S$"
        case "AUD": return "A$"
        case "CAD": return "C$"
        case "CHF": return "CHF "
        default: return code + " "
        }
    }
}

// MARK: - Formatting

enum Fmt {
    static func grouped(_ value: Int) -> String {
        let negative = value < 0
        var digits = String(abs(value))
        var out = ""
        while digits.count > 3 {
            let cut = digits.index(digits.endIndex, offsetBy: -3)
            out = "," + String(digits[cut...]) + out
            digits = String(digits[..<cut])
        }
        out = digits + out
        return negative ? "-" + out : out
    }

    static func compact(_ value: Int) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM", Double(value) / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: "%.1fk", Double(value) / 1_000)
        }
        return String(value)
    }

    static func sats(_ value: Int) -> String {
        grouped(value) + " sats"
    }

    static func fiatValue(_ value: Double, currency: String) -> String {
        let symbol = Currencies.symbol(currency)
        if value >= 1_000 {
            return symbol + grouped(Int(value.rounded()))
        }
        return symbol + String(format: "%.2f", value)
    }

    /// Sats per one unit of fiat — the maxi view of the price.
    static func satsPerFiat(_ fiatPerBtc: Double, currency: String) -> String {
        guard fiatPerBtc > 0 else { return "\u{2014}" }
        let sats = 100_000_000.0 / fiatPerBtc
        return grouped(Int(sats.rounded())) + " sat/" + Currencies.symbol(currency).trimmingCharacters(in: .whitespaces)
    }

    static func percent(_ value: Double) -> String {
        let arrow = value >= 0 ? "\u{25B2}" : "\u{25BC}"
        return arrow + String(format: "%.1f%%", abs(value))
    }

    static func signedPercent(_ value: Double) -> String {
        String(format: "%+.2f%%", value)
    }

    static func ago(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func monthYear(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        return formatter.string(from: date)
    }

    /// "14 Jul 2028" — the halving estimate is a projection, so the day is worth
    /// showing but not worth trusting to a weekday.
    static func dayMonthYear(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }

    static func daysFromBlocks(_ blocks: Int) -> Int {
        Int((Double(blocks) * Bitcoin.blockIntervalSeconds / 86_400).rounded())
    }
}
