import SwiftUI

/// Shared visual language. The popover and the notch are two shells around the
/// same data, so type sizes, icon hit areas, control order and number formatting
/// are defined once here instead of drifting apart per view.
enum Theme {
    // Type ramp
    static let title = Font.system(size: 13, weight: .semibold)
    static let section = Font.system(size: 11, weight: .semibold)
    static let rowLabel = Font.system(size: 12)
    static let rowValue = Font.system(size: 13, weight: .medium)
    static let body = Font.system(size: 13)
    static let caption = Font.system(size: 11)
    static let micro = Font.system(size: 10)
    static let hero = Font.system(size: 16, weight: .semibold)
    static let heroLabel = Font.system(size: 10, weight: .semibold)
    static let chartTitle = Font.system(size: 9, weight: .bold)
    static let miniValue = Font.system(size: 12, weight: .medium)
    static let axis = Font.system(size: 8)
    static let icon = Font.system(size: 12, weight: .semibold)

    // Control geometry
    static let iconHit = CGSize(width: 22, height: 20)

    // Spacing
    static let rowSpacing: CGFloat = 9
    static let notchSpacing: CGFloat = 11
    static let inset: CGFloat = 14
    static let insetWide: CGFloat = 16

    // Surfaces
    static let hairline = Color.primary.opacity(0.10)
}

/// The one icon button in the app: identical glyph size, hit area and tooltip
/// behaviour everywhere, so no control is a hidden 9pt target.
struct IconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 12
    var weight: Font.Weight = .semibold
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .frame(width: Theme.iconHit.width, height: Theme.iconHit.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Checkbox whose label is part of the control. macOS leaves a checkbox label
/// inert — the text looks clickable and does nothing.
struct CheckToggle: View {
    let title: String
    @Binding var isOn: Bool
    var font: Font = Theme.body

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(font)
                .contentShape(Rectangle())
                .onTapGesture { isOn.toggle() }
        }
        .toggleStyle(.checkbox)
    }
}

/// Settings section header, identical in both shells.
struct SectionHeader: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.section)
            .foregroundStyle(.secondary)
    }
}

/// Every number the app shows, formatted once. The popover uses the long forms and
/// the notch uses the short ones, but the underlying value and its rounding can
/// never disagree between the two.
struct Values {
    let block: BlockSummary?
    let fees: FeeEstimates?
    let price: PriceSnapshot?
    let mempool: MempoolStats?
    let difficulty: DifficultyAdjustment?
    let feeContext: FeeContext?
    let satsMode: Bool
    let feeTier: String
    let feeDisplay: String

    static let dash = "\u{2014}"

    init(
        store: StatsStore,
        satsMode: Bool = UserDefaults.standard.bool(forKey: Prefs.satsMode),
        feeTier: String = UserDefaults.standard.string(forKey: Prefs.feeTier) ?? "fastest",
        feeDisplay: String = UserDefaults.standard.string(forKey: Prefs.feeDisplay) ?? "fastest"
    ) {
        self.block = store.block
        self.fees = store.fees
        self.feeContext = store.feeContext
        self.price = store.price
        self.mempool = store.mempool
        self.difficulty = store.difficulty
        self.satsMode = satsMode
        self.feeTier = feeTier
        self.feeDisplay = feeDisplay
    }

    // Block
    var blockText: String {
        block.map { Fmt.grouped($0.height) } ?? Self.dash
    }

    var blockCaption: String? {
        guard let block else { return nil }
        return Fmt.grouped(block.tx_count) + " tx \u{00B7} mined " + Fmt.ago(block.minedAt)
    }

    // Fee
    var feeText: String {
        fees.map { Bitcoin.feeLabel($0, tier: feeTier, display: feeDisplay) } ?? Self.dash
    }

    var feeCaption: String? {
        guard let fees else { return nil }
        return "next " + Bitcoin.feeRate(fees.fastest) + " \u{00B7} 30m " + Bitcoin.feeRate(fees.halfHour)
            + " \u{00B7} 1h " + Bitcoin.feeRate(fees.hour) + " \u{00B7} econ " + Bitcoin.feeRate(fees.economy)
    }

    // Price
    var priceText: String {
        guard let price else { return Self.dash }
        if satsMode {
            return Fmt.satsPerFiat(price.fiatPerBtc, currency: price.currency)
        }
        return Fmt.fiatValue(price.fiatPerBtc, currency: price.currency)
    }

    var priceCaption: String? {
        guard let price else { return nil }
        var pieces: [String] = []
        if satsMode {
            pieces.append(Fmt.fiatValue(price.fiatPerBtc, currency: price.currency) + "/BTC")
        }
        if let change = price.change24h {
            pieces.append("24h " + Fmt.signedPercent(change))
        }
        pieces.append(price.source)
        return pieces.joined(separator: " \u{00B7} ")
    }

    // Halving — short for the notch, long for the popover
    private var halvingInfo: HalvingInfo? {
        block.map { Bitcoin.halving(next: $0.height) }
    }

    var halvingShort: String {
        halvingInfo.map { "\($0.daysLeft)d" } ?? Self.dash
    }

    var halvingDays: String {
        halvingInfo.map { "\($0.daysLeft) days" } ?? Self.dash
    }

    /// One line for the advanced view: which block, and roughly when.
    var halvingEstimate: String? {
        guard let halving = halvingInfo else { return nil }
        return "Halving block " + Fmt.grouped(halving.blockHeight)
            + " \u{00B7} ~" + Fmt.dayMonthYear(halving.estimatedDate)
            + " (" + "\(halving.daysLeft)d)"
    }

    var halvingCaption: String? {
        guard let halving = halvingInfo else { return nil }
        return Fmt.grouped(halving.blocksLeft) + " blocks left \u{00B7} block "
            + Fmt.grouped(halving.blockHeight) + " \u{00B7} ~" + Fmt.monthYear(halving.estimatedDate)
    }

    // Mempool
    var mempoolShort: String {
        mempool.map { Fmt.compact($0.count) } ?? Self.dash
    }

    var mempoolFull: String {
        mempool.map { Fmt.grouped($0.count) + " tx" } ?? Self.dash
    }

    var mempoolCaption: String? {
        guard let mempool else { return nil }
        return String(format: "%.1f MvB backlog", mempool.vsize / 1_000_000)
    }

    // Difficulty
    var difficultyText: String {
        difficulty.map { Fmt.signedPercent($0.difficultyChange) } ?? Self.dash
    }

    var difficultyCaption: String? {
        guard let difficulty else { return nil }
        let days = Fmt.daysFromBlocks(difficulty.remainingBlocks)
        return "in " + Fmt.grouped(difficulty.remainingBlocks) + " blocks (~\(days)d, "
            + "\(Int(difficulty.progressPercent))% done)"
    }
}
