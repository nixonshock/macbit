import SwiftUI
import AppKit

final class NotchUI: ObservableObject {
    @Published var expanded = false

    /// Persisted: the two charts keep whatever zoom the user left them at.
    @Published var expandedChart: Bool = UserDefaults.standard.bool(forKey: Prefs.feeChartExpanded) {
        didSet {
            UserDefaults.standard.set(expandedChart, forKey: Prefs.feeChartExpanded)
        }
    }

    @Published var expandedPriceChart: Bool = UserDefaults.standard.bool(forKey: Prefs.priceChartExpanded) {
        didSet {
            UserDefaults.standard.set(expandedPriceChart, forKey: Prefs.priceChartExpanded)
        }
    }

    /// Persisted: reopening the notch should look the way it was left, not always
    /// snap back to the compact one-line feed.
    @Published var showNewsList: Bool = UserDefaults.standard.bool(forKey: Prefs.newsExpanded) {
        didSet {
            UserDefaults.standard.set(showNewsList, forKey: Prefs.newsExpanded)
        }
    }
}

/// The notch content: a compact dark HUD, with the full settings reachable from
/// its gear. It deliberately does not reuse PanelView — that one is sized for a
/// popover and reads as a window, not as something hanging off the notch.
struct NotchContainer: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var ui: NotchUI
    @ObservedObject var addresses: AddressStore
    @ObservedObject var news: NewsStore

    @AppStorage(Prefs.appearance) private var appearance: String = "auto"
    @Environment(\.colorScheme) private var systemScheme

    /// Resolved here rather than left to AppKit: the content tree is told which
    /// scheme to use, so .primary flips in the same render pass as the switch
    /// instead of on the next window redraw.
    private var dark: Bool {
        switch appearance {
        case "light": return false
        case "dark": return true
        default: return systemScheme == .dark
        }
    }

    var body: some View {
        Group {
            if ui.expanded {
                settings
            } else {
                NotchStats(store: store, ui: ui, news: news)
            }
        }
        .environment(\.colorScheme, dark ? .dark : .light)
        .frame(width: Theme.hudWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(dark
                      ? Color(white: 0.06).opacity(0.97)
                      : Color(white: 0.98).opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var settings: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                IconButton(symbol: "chevron.left", help: "Back to stats") {
                    ui.expanded = false
                }
                Text("Settings")
                    .font(Theme.title)
                Spacer()
            }
            .padding(.horizontal, Theme.insetWide)
            .padding(.top, 12)

            SettingsContent(store: store, addresses: addresses, news: news, width: Theme.hudWidth)
        }
        .padding(.bottom, 10)
    }
}

struct NotchStats: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var ui: NotchUI
    @ObservedObject var news: NewsStore

    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.feeDisplay) private var feeDisplay: String = "fastest"
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false
    @AppStorage(Prefs.currency) private var currency: String = "USD"
    @AppStorage(Prefs.newsInNotch) private var newsInNotch: Bool = true
    @AppStorage(Prefs.hudAdvanced) private var hudAdvanced: Bool = false

    /// Same numbers the popover shows, short forms only.
    private var values: Values {
        Values(store: store, satsMode: satsMode, feeTier: feeTier, feeDisplay: feeDisplay)
    }

    var body: some View {
        VStack(spacing: 11) {
            toolbar
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)

            HStack(spacing: 0) {
                cell("BLOCK", blockValue, wide: true)
                    .help(values.blockCaption ?? "Latest block")
                verticalDivider
                cell(feeLabel, feeValue, wide: true, labelColor: feeLabelColor)
                verticalDivider
                cell("PRICE", priceValue, wide: true, suffix: priceChange)
            }

            HStack(spacing: 0) {
                mini("Halving", halvingValue)
                mini("Mempool", mempoolValue)
                mini("Difficulty", difficultyValue)
            }

            if hudAdvanced {
                if let estimate = values.halvingEstimate {
                    Text(estimate)
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let network = values.networkCaption {
                    Text(network)
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !store.fearGreed.isEmpty {
                    FearGreedView(points: store.fearGreed)
                }

                priceChart

                feeChart
            }

            if hudAdvanced && newsInNotch {
                HStack(spacing: 6) {
                    IconButton(symbol: "chevron.left", help: "Previous headline", size: 11) {
                        news.goPrevious()
                    }

                    Button(action: openCurrentHeadline) {
                        HStack(spacing: 4) {
                            Text("NEWS")
                                .font(Theme.chartTitle)
                                .foregroundStyle(.secondary)
                            Text(news.current?.title ?? "Loading headlines\u{2026}")
                                .font(Theme.micro)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if news.items.count > 1 {
                        Text("\(news.index + 1)/\(news.items.count)")
                            .font(Theme.axis)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if let date = news.current?.date {
                        Text(Fmt.ago(date))
                            .font(Theme.axis)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Spacer(minLength: 0)

                    IconButton(symbol: "chevron.right", help: "Next headline", size: 11) {
                        news.goNext()
                    }

                    IconButton(symbol: ui.showNewsList ? "chevron.up" : "list.bullet", help: "All headlines", size: 11) {
                        ui.showNewsList.toggle()
                    }

                    IconButton(symbol: "xmark", help: "Hide news \u{2014} bring it back with the newspaper button below", size: 10) {
                        newsInNotch = false
                    }
                }

                if ui.showNewsList {
                    // Twenty headlines do not fit in a notch HUD, so the list
                    // scrolls inside a fixed window instead of stretching the panel.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            if news.items.isEmpty {
                                Text("No headlines yet.")
                                    .font(Theme.micro)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(Array(news.items.enumerated()), id: \.element.id) { pair in
                                    Button(action: { open(pair.element.link) }) {
                                        HStack(spacing: 5) {
                                            Text("\(pair.offset + 1)")
                                                .font(Theme.axis)
                                                .foregroundStyle(.secondary)
                                                .frame(width: 16, alignment: .trailing)
                                            Text(pair.element.title)
                                                .font(Theme.micro)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                            Spacer(minLength: 0)
                                            if let date = pair.element.date {
                                                Text(Fmt.ago(date))
                                                    .font(Theme.axis)
                                                    .foregroundStyle(.secondary)
                                                    .monospacedDigit()
                                            }
                                        }
                                        .contentShape(Rectangle())
                                        .background(
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .fill(pair.element.id == news.current?.id
                                                      ? Color.primary.opacity(0.06)
                                                      : Color.clear)
                                        )
                                        .overlay(alignment: .leading) {
                                            if pair.element.id == news.current?.id {
                                                RoundedRectangle(cornerRadius: 1)
                                                    .fill(Color.orange.opacity(0.85))
                                                    .frame(width: 2)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 190)
                    .padding(.top, 2)
                }
            }

        }
        .padding(.horizontal, Theme.insetWide)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    /// Status and controls live at the top, like every other menu bar popover: the
    /// things you reach for are the first row, not something you scroll to.
    private var toolbar: some View {
        HStack(spacing: 6) {
            Text(store.lastUpdated.map { "Updated " + Fmt.ago($0) } ?? "Updating\u{2026}")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button(action: { hudAdvanced.toggle() }) {
                Text(hudAdvanced ? "Basic" : "Advanced")
                    .font(Theme.axis)
                    .foregroundStyle(Color.orange)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(hudAdvanced ? "Hide charts and news" : "Show charts and news")
            IconButton(symbol: "arrow.clockwise", help: "Refresh now") {
                store.refresh()
            }
            if !newsInNotch {
                IconButton(symbol: "newspaper", help: "Show news", size: 12) {
                    newsInNotch = true
                }
            }
            IconButton(symbol: "slider.horizontal.3", help: "Settings", size: 12) {
                ui.expanded = true
            }
            IconButton(symbol: "power", help: "Quit MacRabbit", size: 12) {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(width: 1, height: 30)
            .padding(.horizontal, 12)
    }

    private var feeLabelColor: Color {
        switch store.feeContext?.label {
        case "cheap": return .green
        case "dear": return .orange
        default: return .secondary
        }
    }

    /// "FEE" alone is a number with no meaning; the week tells you whether to act.
    private var feeLabel: String {
        guard let context = store.feeContext else { return "FEE" }
        return "FEE \u{00B7} " + context.label.uppercased()
    }

    private func cell(_ label: String, _ value: String, wide: Bool, labelColor: Color = .secondary,
                      suffix: (text: String, color: Color)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(Theme.heroLabel)
                .foregroundStyle(labelColor)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value)
                    .font(Theme.hero)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let suffix {
                    Text(suffix.text)
                        .font(Theme.miniValue)
                        .monospacedDigit()
                        .foregroundStyle(suffix.color)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mini(_ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(Theme.miniValue)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
    }

    // MARK: - Values

    private var blockValue: String { values.blockText }
    private var feeValue: String { values.feeText }
    private var priceValue: String { values.priceText }

    /// 24h move, coloured the way a trader reads it: up is green, down is red.
    private var priceChange: (text: String, color: Color)? {
        guard let change = store.price?.change24h else { return nil }
        return (String(format: "%+.2f%%", change), change >= 0 ? .green : .red)
    }
    private var halvingValue: String { values.halvingShort }
    private var mempoolValue: String { values.mempoolShort }
    private var difficultyValue: String { values.difficultyText }

    private func open(_ link: String) {
        guard let url = URL(string: link) else { return }
        NSWorkspace.shared.open(url)
    }

    private func openCurrentHeadline() {
        guard let headline = news.current else { return }
        open(headline.link)
    }

    // MARK: - Charts

    private var priceChart: some View {
        PriceChartView(
            samples: store.priceSamples,
            markers: store.blockMarkers,
            expanded: ui.expandedPriceChart,
            currency: currency,
            onToggle: { ui.expandedPriceChart.toggle() }
        )
    }

    private var feeChart: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("FEE \u{00B7} 4H")
                    .font(Theme.chartTitle)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(rangeLabel)
                    .font(Theme.micro)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                IconButton(symbol: ui.expandedChart ? "minus.magnifyingglass" : "plus.magnifyingglass", help: ui.expandedChart ? "Smaller chart" : "Bigger chart", size: 10) {
                    ui.expandedChart.toggle()
                }
            }

            if store.feeSamples.count > 1 {
                FeeChartView(samples: store.feeSamples, expanded: ui.expandedChart)
            } else {
                Text("Collecting fee history\u{2026}")
                    .font(Theme.micro)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 34)
            }
        }
    }

    private var rangeLabel: String {
        let fees = store.feeSamples.map { $0.fee }
        guard let low = fees.min(), let high = fees.max() else { return "" }
        return "\(Int(low.rounded()))\u{2013}\(Int(high.rounded())) sat/vB"
    }
}

/// Four hour fee-rate chart with axes. Compact mode shows the high/low and the
/// window hours; expanded mode adds gridlines, a mid label and hourly ticks.
struct FeeChartView: View {
    let samples: [FeeSample]
    var expanded: Bool

    private let window: Double = 4 * 3600

    private var fees: [Double] { samples.map { $0.fee } }
    private var low: Double { max(fees.min() ?? 0, 0) }
    private var high: Double { max(fees.max() ?? 1, low + 1) }
    private var now: Double { Date().timeIntervalSince1970 }

    var body: some View {
        VStack(spacing: 3) {
            HStack(alignment: .top, spacing: 5) {
                yLabels
                plot
            }
            xLabels
                .padding(.leading, 33)
        }
    }

    private var yLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(short(high))
            if expanded {
                Spacer(minLength: 0)
                Text(short((high + low) / 2))
            }
            Spacer(minLength: 0)
            Text(short(low))
        }
        .font(Theme.axis)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .frame(width: 28, height: expanded ? 150 : 34, alignment: .trailing)
    }

    private var plot: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }
            let start = now - window
            let span = max(high - low, 1)

            func point(_ sample: FeeSample) -> CGPoint {
                let xRatio = min(max((sample.t - start) / window, 0), 1)
                let yRatio = min(max((sample.fee - low) / span, 0), 1)
                return CGPoint(
                    x: size.width * CGFloat(xRatio),
                    y: size.height - 2 - CGFloat(yRatio) * (size.height - 4)
                )
            }

            if expanded {
                for step in 1...3 {
                    let y = size.height * CGFloat(step) / 4
                    var rule = Path()
                    rule.move(to: CGPoint(x: 0, y: y))
                    rule.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(rule, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.5)

                    let x = size.width * CGFloat(step) / 4
                    var column = Path()
                    column.move(to: CGPoint(x: x, y: 0))
                    column.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(column, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.5)
                }
            }

            guard let first = samples.first, let last = samples.last else { return }

            var line = Path()
            line.move(to: point(first))
            for sample in samples.dropFirst() {
                line.addLine(to: point(sample))
            }

            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            area.addLine(to: point(first))
            for sample in samples.dropFirst() {
                area.addLine(to: point(sample))
            }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.closeSubpath()

            context.fill(area, with: .linearGradient(
                Gradient(colors: [Color.green.opacity(0.30), Color.green.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            ))
            context.stroke(line, with: .color(Color.green.opacity(0.9)), lineWidth: expanded ? 1.6 : 1.4)

            let dot = point(last)
            let marker = Path(ellipseIn: CGRect(x: dot.x - 2, y: dot.y - 2, width: 4.5, height: 4.5))
            context.fill(marker, with: .color(Color.green))
        }
        .frame(height: expanded ? 150 : 34)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var xLabels: some View {
        HStack(spacing: 0) {
            Text("\u{2212}4h")
            Spacer(minLength: 2)
            if expanded {
                Text("\u{2212}3h")
                Spacer(minLength: 2)
            }
            Text("\u{2212}2h")
            Spacer(minLength: 2)
            if expanded {
                Text("\u{2212}1h")
                Spacer(minLength: 2)
            }
            Text("now")
        }
        .font(Theme.axis)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    private func short(_ value: Double) -> String {
        Bitcoin.feeRate(value)
    }
}


/// Four hour price chart with a dot per block found. Hovering a dot shows the
/// block height, the time and the price at that moment; the same button as the fee
/// chart expands it.
struct PriceChartView: View {
    let samples: [PriceSample]
    let markers: [BlockMarker]
    let expanded: Bool
    let currency: String
    let onToggle: () -> Void

    @State private var hoverX: CGFloat?
    @State private var plotWidth: CGFloat = 320

    private let window: Double = 4 * 3600

    /// Blocks found inside the same four hour window as the line. Twenty-four is the
    /// protocol target at one block per ten minutes, so the percentage is against
    /// that: under 100% means blocks are arriving slower than target, not that the
    /// network is congested.
    private var blocksInWindow: Int {
        markers.filter { $0.t >= now - window }.count
    }

    private var blockPercent: Int {
        Int((Double(blocksInWindow) / 24 * 100).rounded())
    }

    /// The count is only shown when the stored window really reaches back four
    /// hours. A partial window would print a low number that reads as a network
    /// fact when it is a gap in what this app happened to record.
    private var markersCoverWindow: Bool {
        guard let first = markers.first else { return false }
        return first.t <= now - window + 900
    }

    private var blockCounter: String? {
        markersCoverWindow ? "\(blocksInWindow)/24 blocks \u{00B7} \(blockPercent)%" : nil
    }

    private var blockCounterColor: Color {
        blockPercent < 70 ? .orange : .secondary
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var now: Double { Date().timeIntervalSince1970 }
    private var prices: [Double] { samples.map { $0.p } }

    /// Green when the window closed up, red when it closed down. The hover readout
    /// is a block time and price, not a change, so it stays neutral.
    private var changeColor: Color {
        guard let first = prices.first, let last = prices.last, first > 0 else { return .secondary }
        let change = last / first - 1
        if abs(change) < 0.0005 { return .secondary }
        return change > 0 ? .green : .red
    }
    private var low: Double { (prices.min() ?? 0) * 0.9995 }
    private var high: Double { max((prices.max() ?? 1) * 1.0005, low + 1) }

    private func xFraction(_ t: Double) -> CGFloat {
        CGFloat(min(max((t - (now - window)) / window, 0), 1))
    }

    private func priceNear(_ t: Double) -> Double? {
        guard !samples.isEmpty else { return nil }
        var best = samples[0]
        for sample in samples where abs(sample.t - t) < abs(best.t - t) {
            best = sample
        }
        return abs(best.t - t) < 1800 ? best.p : nil
    }

    private var hoveredMarker: BlockMarker? {
        guard let hoverX, plotWidth > 1 else { return nil }
        var best: BlockMarker?
        var bestDistance: CGFloat = 14
        for marker in markers {
            let distance = abs(xFraction(marker.t) * plotWidth - hoverX)
            if distance < bestDistance {
                bestDistance = distance
                best = marker
            }
        }
        return best
    }

    /// The move across the window, shown next to the title: it describes the line,
    /// so it belongs with the label rather than floating at the far right next to a
    /// statistic about blocks.
    private var windowChange: String {
        guard let first = prices.first, let last = prices.last, first > 0 else { return "" }
        return Fmt.signedPercent((last / first - 1) * 100)
    }

    /// Hovering a block dot replaces the right-hand side with that block's details.
    private var hoverReadout: String? {
        guard let marker = hoveredMarker else { return nil }
        var parts = ["#" + Fmt.grouped(marker.height), Self.clock.string(from: Date(timeIntervalSince1970: marker.t))]
        if let price = priceNear(marker.t) {
            parts.append(Fmt.fiatValue(price, currency: currency))
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("PRICE \u{00B7} 4H")
                    .font(Theme.chartTitle)
                    .foregroundStyle(.secondary)
                Text(windowChange)
                    .font(Theme.micro)
                    .foregroundStyle(changeColor)
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let hover = hoverReadout {
                    Text(hover)
                        .font(Theme.micro)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if let counter = blockCounter {
                    Text(counter)
                        .font(Theme.axis)
                        .foregroundStyle(blockCounterColor)
                        .monospacedDigit()
                        .lineLimit(1)
                        .help("Blocks mined in the last four hours. 24 is the protocol target.")
                }
                IconButton(
                    symbol: expanded ? "minus.magnifyingglass" : "plus.magnifyingglass",
                    help: expanded ? "Smaller chart" : "Bigger chart",
                    size: 10
                ) {
                    onToggle()
                }
            }

            HStack(alignment: .top, spacing: 5) {
                yLabels
                plot
            }

            xLabels
                .padding(.leading, 33)
        }
    }

    private var yLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(short(high))
            if expanded {
                Spacer(minLength: 0)
                Text(short((high + low) / 2))
            }
            Spacer(minLength: 0)
            Text(short(low))
        }
        .font(Theme.axis)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .frame(width: 28, height: expanded ? 150 : 34, alignment: .trailing)
    }

    private var plot: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }
            let start = now - window
            let span = max(high - low, 1)

            func point(t: Double, p: Double) -> CGPoint {
                let xRatio = min(max((t - start) / window, 0), 1)
                let yRatio = min(max((p - low) / span, 0), 1)
                return CGPoint(
                    x: size.width * CGFloat(xRatio),
                    y: size.height - 2 - CGFloat(yRatio) * (size.height - 4)
                )
            }

            if expanded {
                for step in 1...3 {
                    let y = size.height * CGFloat(step) / 4
                    var rule = Path()
                    rule.move(to: CGPoint(x: 0, y: y))
                    rule.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(rule, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.5)

                    let x = size.width * CGFloat(step) / 4
                    var column = Path()
                    column.move(to: CGPoint(x: x, y: 0))
                    column.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(column, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.5)
                }
            }

            guard let first = samples.first, let last = samples.last else { return }

            var line = Path()
            line.move(to: point(t: first.t, p: first.p))
            for sample in samples.dropFirst() {
                line.addLine(to: point(t: sample.t, p: sample.p))
            }

            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            area.addLine(to: point(t: first.t, p: first.p))
            for sample in samples.dropFirst() {
                area.addLine(to: point(t: sample.t, p: sample.p))
            }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.closeSubpath()

            context.fill(area, with: .linearGradient(
                Gradient(colors: [Color.orange.opacity(0.28), Color.orange.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            ))
            context.stroke(line, with: .color(Color.orange.opacity(0.9)), lineWidth: expanded ? 1.6 : 1.4)

            let radius: CGFloat = expanded ? 2.4 : 1.8
            for marker in markers {
                guard let price = priceNear(marker.t) else { continue }
                let p = point(t: marker.t, p: price)
                let dot = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(Color.primary.opacity(0.85)))
            }

            if let hovered = hoveredMarker, let price = priceNear(hovered.t) {
                let p = point(t: hovered.t, p: price)
                var guide = Path()
                guide.move(to: CGPoint(x: p.x, y: 0))
                guide.addLine(to: CGPoint(x: p.x, y: size.height))
                context.stroke(guide, with: .color(Color.primary.opacity(0.22)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))

                let ring = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: ring), with: .color(Color.orange))
                context.stroke(Path(ellipseIn: ring), with: .color(Color.primary), lineWidth: 1)
            }
        }
        .frame(height: expanded ? 150 : 34)
        .background(GeometryReader { geo in
            Color.clear.onAppear { plotWidth = geo.size.width }
        })
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                hoverX = point.x
            case .ended:
                hoverX = nil
            }
        }
    }

    private var xLabels: some View {
        HStack(spacing: 0) {
            Text("\u{2212}4h")
            Spacer(minLength: 2)
            if expanded {
                Text("\u{2212}3h")
                Spacer(minLength: 2)
            }
            Text("\u{2212}2h")
            Spacer(minLength: 2)
            if expanded {
                Text("\u{2212}1h")
                Spacer(minLength: 2)
            }
            Text("now")
        }
        .font(Theme.axis)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    /// Compact axis labels: $96.4k above 10k, two decimals below it.
    private func short(_ value: Double) -> String {
        let symbol = Currencies.symbol(currency)
        if value >= 10_000 {
            return symbol + String(format: "%.1fk", value / 1000)
        }
        if value >= 1000 {
            return symbol + String(format: "%.2fk", value / 1000)
        }
        return symbol + String(format: "%.0f", value)
    }
}
