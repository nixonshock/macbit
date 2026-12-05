import Foundation

// MARK: - Network payloads

struct FeeEstimates: Decodable {
    let fastestFee: Int
    let halfHourFee: Int
    let hourFee: Int
    let economyFee: Int
}

struct MempoolStats: Decodable {
    let count: Int
    let vsize: Double
}

struct FeeRatePoint: Decodable {
    let timestamp: Double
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

struct BlockSummary: Decodable {
    let height: Int
    let timestamp: Double
    let tx_count: Int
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
    static func feeLabel(_ fees: FeeEstimates, tier: String, display: String) -> String {
        if display == "all" {
            return "L\(fees.hourFee) M\(fees.halfHourFee) H\(fees.fastestFee) sat/vB"
        }
        return "\(Bitcoin.tier(fees, tier)) sat/vB"
    }

    static func tier(_ fees: FeeEstimates, _ tier: String) -> Int {
        switch tier {
        case "halfHour": return fees.halfHourFee
        case "hour": return fees.hourFee
        case "economy": return fees.economyFee
        default: return fees.fastestFee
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

    static func daysFromBlocks(_ blocks: Int) -> Int {
        Int((Double(blocks) * Bitcoin.blockIntervalSeconds / 86_400).rounded())
    }
}
