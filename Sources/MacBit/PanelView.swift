import SwiftUI
import AppKit

final class PanelUI: ObservableObject {
    @Published var showSettings = false
}

struct PanelView: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var addresses: AddressStore
    @StateObject private var ui = PanelUI()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if ui.showSettings {
                SettingsContent(store: store, addresses: addresses, width: 340)
            } else {
                StatsContent(store: store)
            }
            Divider()
            footer
        }
        .frame(width: 340)
        .onAppear { store.refreshIfStale() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Bitcoin").font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 8)
            if store.isLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            Button(action: { ui.showSettings.toggle() }) {
                Image(systemName: ui.showSettings ? "chevron.left" : "slider.horizontal.3")
                    .font(.system(size: 12))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help(ui.showSettings ? "Back to stats" : "Choose what the menu bar shows")
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let updated = store.lastUpdated {
                Text("Updated " + Fmt.ago(updated))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text("Updating\u{2026}")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Refresh") { store.refresh() }
                .buttonStyle(.plain)
                .font(.system(size: 11))
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 11))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Stats

struct StatRow: View {
    let label: String
    let value: String
    let caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
            }
            if let caption = caption, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct StatsContent: View {
    @ObservedObject var store: StatsStore
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false
    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.feeDisplay) private var feeDisplay: String = "fastest"

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            StatRow(label: "Block", value: blockValue, caption: blockCaption)
            StatRow(label: "Fees", value: feeValue, caption: feeCaption)
            StatRow(label: "Mempool", value: mempoolValue, caption: mempoolCaption)
            StatRow(label: "Difficulty", value: difficultyValue, caption: difficultyCaption)
            StatRow(label: "Halving", value: halvingValue, caption: halvingCaption)
            StatRow(label: "Price", value: priceValue, caption: priceCaption)

            if let error = store.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var blockValue: String {
        guard let block = store.block else { return "\u{2014}" }
        return Fmt.grouped(block.height)
    }

    private var blockCaption: String? {
        guard let block = store.block else { return nil }
        return "\(block.tx_count) tx \u{00B7} mined " + Fmt.ago(block.minedAt)
    }

    private var feeValue: String {
        guard let fees = store.fees else { return "\u{2014}" }
        return Bitcoin.feeLabel(fees, tier: feeTier, display: feeDisplay)
    }

    private var feeCaption: String? {
        guard let fees = store.fees else { return nil }
        return "fastest \(fees.fastestFee) \u{00B7} 30m \(fees.halfHourFee) \u{00B7} 1h \(fees.hourFee) \u{00B7} econ \(fees.economyFee)"
    }

    private var mempoolValue: String {
        guard let mempool = store.mempool else { return "\u{2014}" }
        return Fmt.grouped(mempool.count) + " tx"
    }

    private var mempoolCaption: String? {
        guard let mempool = store.mempool else { return nil }
        return String(format: "%.1f MvB backlog", mempool.vsize / 1_000_000)
    }

    private var difficultyValue: String {
        guard let difficulty = store.difficulty else { return "\u{2014}" }
        return Fmt.signedPercent(difficulty.difficultyChange)
    }

    private var difficultyCaption: String? {
        guard let difficulty = store.difficulty else { return nil }
        let days = Fmt.daysFromBlocks(difficulty.remainingBlocks)
        return "in \(Fmt.grouped(difficulty.remainingBlocks)) blocks (~\(days)d, \(Int(difficulty.progressPercent))% done)"
    }

    private var halvingValue: String {
        guard let block = store.block else { return "\u{2014}" }
        let halving = Bitcoin.halving(next: block.height)
        return "\(halving.daysLeft) days"
    }

    private var halvingCaption: String? {
        guard let block = store.block else { return nil }
        let halving = Bitcoin.halving(next: block.height)
        return "\(Fmt.grouped(halving.blocksLeft)) blocks left \u{00B7} block \(Fmt.grouped(halving.blockHeight)) \u{00B7} ~" + Fmt.monthYear(halving.estimatedDate)
    }

    private var priceValue: String {
        guard let price = store.price else { return "\u{2014}" }
        if satsMode {
            return Fmt.satsPerFiat(price.fiatPerBtc, currency: price.currency)
        }
        return Fmt.fiatValue(price.fiatPerBtc, currency: price.currency)
    }

    private var priceCaption: String? {
        guard let price = store.price else { return nil }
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
}

// MARK: - Settings

struct SettingsContent: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var addresses: AddressStore
    var width: CGFloat
    @ObservedObject private var alerts = Alerts.shared
    @StateObject private var draft = AddressDraft()

    @AppStorage(Prefs.notifyNewBlock) private var notifyNewBlock: Bool = false
    @AppStorage(Prefs.notifyDifficulty) private var notifyDifficulty: Bool = false
    @AppStorage(Prefs.priceMoveAlert) private var priceMoveAlert: Bool = false
    @AppStorage(Prefs.priceMovePercent) private var priceMovePercent: Int = 3
    @AppStorage(Prefs.addressAlert) private var addressAlert: Bool = false
    @AppStorage(Prefs.feeDropAlert) private var feeDropAlert: Bool = false
    @AppStorage(Prefs.feeDropTarget) private var feeDropTarget: Int = 1
    @AppStorage(Prefs.highFeeAlert) private var highFeeAlert: Bool = false
    @AppStorage(Prefs.highFeeThreshold) private var highFeeThreshold: Int = 50
    @AppStorage(Prefs.newsInNotch) private var newsInNotch: Bool = true

    @AppStorage(Prefs.showHeight) private var showHeight: Bool = true
    @AppStorage(Prefs.showFee) private var showFee: Bool = true
    @AppStorage(Prefs.showPrice) private var showPrice: Bool = true
    @AppStorage(Prefs.showChange) private var showChange: Bool = false
    @AppStorage(Prefs.showHalving) private var showHalving: Bool = true
    @AppStorage(Prefs.showDifficulty) private var showDifficulty: Bool = false
    @AppStorage(Prefs.showMempool) private var showMempool: Bool = false
    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.feeDisplay) private var feeDisplay: String = "fastest"
    @AppStorage(Prefs.currency) private var currency: String = "USD"
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false
    @AppStorage(Prefs.refreshSeconds) private var refreshSeconds: Int = 60
    @AppStorage(Prefs.displayMode) private var displayMode: String = "menu"
    @AppStorage(Prefs.menuOrder) private var menuOrder: String = MenuSegment.encode(MenuSegment.defaultOrder)

    private var order: [MenuSegment] {
        MenuSegment.ordered(from: menuOrder)
    }

    /// Each segment keeps its own @AppStorage boolean; this maps a row to the right
    /// one so a dynamic, reorderable list still writes through the same keys.
    private func toggleBinding(_ segment: MenuSegment) -> Binding<Bool> {
        switch segment {
        case .height: return $showHeight
        case .fee: return $showFee
        case .price: return $showPrice
        case .change: return $showChange
        case .halving: return $showHalving
        case .difficulty: return $showDifficulty
        case .mempool: return $showMempool
        }
    }

    private func move(_ segment: MenuSegment, by offset: Int) {
        var list = order
        guard let index = list.firstIndex(of: segment) else { return }
        let target = index + offset
        guard target >= 0, target < list.count else { return }
        list.swapAt(index, target)
        menuOrder = MenuSegment.encode(list)
    }

    var body: some View {
        ScrollView {
            content
        }
        .frame(width: width, height: 470)
        .onChange(of: notifyNewBlock) { value in
            if value { alerts.request() }
        }
        .onChange(of: notifyDifficulty) { value in
            if value { alerts.request() }
        }
        .onChange(of: priceMoveAlert) { value in
            if value { alerts.request() }
        }
        .onChange(of: feeDropAlert) { value in
            if value { alerts.request(); store.refresh(scope: .all) }
        }
        .onChange(of: highFeeAlert) { value in
            if value { alerts.request(); store.refresh(scope: .all) }
        }
        .onChange(of: addressAlert) { value in
            if value { alerts.request() }
            addresses.startIfNeeded()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            preview

            settingRow("Show in") {
                Picker("", selection: $displayMode) {
                    Text("Menu bar").tag("menu")
                    Text("Notch").tag("notch")
                    Text("Both").tag("both")
                }
                .labelsHidden()
                .frame(width: 120)
            }

            Text("MENU BAR ITEMS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 5) {
                ForEach(order) { segment in
                    HStack(spacing: 6) {
                        Toggle("", isOn: toggleBinding(segment))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                        Text(segment.title)
                            .font(.system(size: 13))
                        Spacer(minLength: 4)
                        Button(action: { move(segment, by: -1) }) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 22, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(order.first == segment)
                        .help("Move left")
                        Button(action: { move(segment, by: 1) }) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 22, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(order.last == segment)
                        .help("Move right")
                    }
                }
            }

            Text("Order runs left to right in the menu bar.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Divider()

            Text("NOTIFICATIONS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Toggle("New block found", isOn: $notifyNewBlock)
                Toggle("Difficulty adjustment", isOn: $notifyDifficulty)
                eventRow("Price move", isOn: $priceMoveAlert) {
                    numberField($priceMovePercent, width: 28)
                    unit("% / hour")
                }
                eventRow("Fee dropped to", isOn: $feeDropAlert) {
                    numberField($feeDropTarget, width: 30)
                    unit("sat/vB")
                }
                eventRow("High fee", isOn: $highFeeAlert) {
                    numberField($highFeeThreshold, width: 30)
                    unit("sat/vB")
                }
                eventRow("Address activity", isOn: $addressAlert) {
                    EmptyView()
                }
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 13))

            HStack(spacing: 8) {
                if alerts.denied {
                    Text("Blocked in System Settings \u{203A} Notifications")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
                Button("Send test") { alerts.test() }
                    .font(.system(size: 12))
            }

            Divider()

            Text("WATCHED ADDRESSES")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 5) {
                TextField("address", text: $draft.address)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                TextField("label", text: $draft.label)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .frame(width: 70)
                Button("Add") {
                    addresses.add(draft.address, label: draft.label)
                    draft.address = ""
                    draft.label = ""
                }
                .font(.system(size: 12))
            }

            if addresses.addresses.isEmpty {
                Text("Add an address to watch it for transactions.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(addresses.addresses) { item in
                    HStack(spacing: 6) {
                        Text(item.label)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(balanceText(item.address))
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button(action: { addresses.remove(item.address) }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .frame(width: 18, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let error = addresses.lastError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }

            Divider()

            Text("NOTCH NEWS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Toggle("Bitcoin Magazine headlines", isOn: $newsInNotch)
                .toggleStyle(.checkbox)
                .font(.system(size: 13))

            Divider()

            settingRow("Fee display") {
                Picker("", selection: $feeDisplay) {
                    Text("Fastest only").tag("fastest")
                    Text("All (L M H)").tag("all")
                }
                .labelsHidden()
                .frame(width: 130)
            }

            settingRow("Fee tier") {
                Picker("", selection: $feeTier) {
                    Text("Fastest").tag("fastest")
                    Text("30 min").tag("halfHour")
                    Text("1 hour").tag("hour")
                    Text("Economy").tag("economy")
                }
                .labelsHidden()
                .frame(width: 120)
                .disabled(feeDisplay == "all")
                .opacity(feeDisplay == "all" ? 0.4 : 1)
            }

            Text(feeDisplay == "all"
                 ? "L = low priority (1h), M = medium (30m), H = high (next block)."
                 : "Fee tier chooses which of mempool.space's estimates is shown.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            settingRow("Currency") {
                Picker("", selection: $currency) {
                    ForEach(Currencies.codes, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }

            settingRow("Refresh") {
                Picker("", selection: $refreshSeconds) {
                    Text("15s").tag(15)
                    Text("30s").tag(30)
                    Text("1 min").tag(60)
                    Text("2 min").tag(120)
                    Text("5 min").tag(300)
                }
                .labelsHidden()
                .frame(width: 120)
            }

            Toggle("Price shown in sats per \(currency)", isOn: $satsMode)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("MENU BAR NOW")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(LabelBuilder.text(store: store, prefs: LabelPrefs.current()))
                .font(.system(size: 12))
                .monospacedDigit()
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .textBackgroundColor))
                .cornerRadius(6)
        }
    }

    private func settingRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 12))
            Spacer(minLength: 8)
            content()
        }
    }

    private func eventRow<Content: View>(
        _ title: String,
        isOn: Binding<Bool>,
        @ViewBuilder trailing: () -> Content
    ) -> some View {
        HStack(spacing: 5) {
            Toggle(title, isOn: isOn)
                .toggleStyle(.checkbox)
            Spacer(minLength: 2)
            trailing()
        }
        .font(.system(size: 13))
    }

    private func numberField(_ value: Binding<Int>, width: CGFloat) -> some View {
        TextField("", value: value, format: .number)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(.system(size: 12))
            .frame(width: width)
    }

    private func unit(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
    }

    private func balanceText(_ address: String) -> String {
        guard let stat = addresses.stats[address] else { return "\u{2014}" }
        return Fmt.sats(Int(stat.balanceSats.rounded()))
    }
}
