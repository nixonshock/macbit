import SwiftUI
import AppKit

final class PanelUI: ObservableObject {
    @Published var showSettings = false
}

struct PanelView: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var addresses: AddressStore
    @ObservedObject var news: NewsStore
    /// Owned by AppDelegate so a right click on the status item can open it on the
    /// settings pane.
    @ObservedObject var ui: PanelUI

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if ui.showSettings {
                SettingsContent(store: store, addresses: addresses, news: news, width: 340)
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
        HStack(spacing: 6) {
            if ui.showSettings {
                IconButton(symbol: "chevron.left", help: "Back to stats") {
                    ui.showSettings = false
                }
            }
            Text(ui.showSettings ? "Settings" : "Bitcoin")
                .font(Theme.title)
            Spacer(minLength: 8)
            if store.isLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
        }
        .padding(.horizontal, Theme.inset)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    /// Same right-hand control cluster as the notch footer: refresh, settings, quit.
    private var footer: some View {
        HStack(spacing: 4) {
            Text(store.lastUpdated.map { "Updated " + Fmt.ago($0) } ?? "Updating\u{2026}")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            IconButton(symbol: "arrow.clockwise", help: "Refresh now") {
                store.refresh()
            }
            IconButton(symbol: "slider.horizontal.3", help: "Settings") {
                ui.showSettings.toggle()
            }
            IconButton(symbol: "power", help: "Quit MacRabbit") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 6)
    }
}

// MARK: - Stats

struct StatRow: View {
    let label: String
    let value: String
    let caption: String?
    /// A short, coloured qualifier next to the value — "cheap", "dear".
    var badge: String? = nil
    var badgeColor: Color = .secondary
    var badgeHelp: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(Theme.rowLabel)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(value)
                    .font(Theme.rowValue)
                    .monospacedDigit()
                if let badge {
                    Text(badge)
                        .font(Theme.micro)
                        .foregroundStyle(badgeColor)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(badgeColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                        .help(badgeHelp ?? badge)
                }
            }
            if let caption = caption, !caption.isEmpty {
                Text(caption)
                    .font(Theme.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct StatsContent: View {
    @ObservedObject var store: StatsStore
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false

    /// Cheap is good news for a sender, dear is bad: green and amber, everything in
    /// between stays quiet grey so the colour keeps meaning something.
    private func contextColor(_ context: FeeContext?) -> Color {
        switch context?.label {
        case "cheap": return .green
        case "dear": return .orange
        default: return .secondary
        }
    }

    private var feeContextHelp: String? {
        guard let context = store.feeContext else { return nil }
        return "At the " + String(Int(context.percentile.rounded())) + "th percentile of the past week's blocks"
    }
    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.feeDisplay) private var feeDisplay: String = "fastest"

    private var values: Values {
        Values(store: store, satsMode: satsMode, feeTier: feeTier, feeDisplay: feeDisplay)
    }

    /// Same order as the notch: block, fee, price, then the three secondary rows.
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.rowSpacing) {
            StatRow(label: "Block", value: values.blockText, caption: values.blockCaption)
            StatRow(
                label: "Fee",
                value: values.feeText,
                caption: values.feeCaption,
                badge: values.feeContext?.label,
                badgeColor: contextColor(values.feeContext),
                badgeHelp: feeContextHelp
            )
            StatRow(label: "Price", value: values.priceText, caption: values.priceCaption)
            StatRow(label: "Halving", value: values.halvingDays, caption: values.halvingCaption)
            StatRow(label: "Mempool", value: values.mempoolFull, caption: values.mempoolCaption)
            StatRow(label: "Difficulty", value: values.difficultyText, caption: values.difficultyCaption)

            if let error = store.lastError {
                Text(error)
                    .font(Theme.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 10)
    }
}

// MARK: - Settings

struct SettingsContent: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var addresses: AddressStore
    @ObservedObject var news: NewsStore
    var width: CGFloat
    @ObservedObject private var alerts = Alerts.shared
    @StateObject private var draft = AddressDraft()
    @StateObject private var launch = LaunchAtLogin()

    @AppStorage(Prefs.notifyNewBlock) private var notifyNewBlock: Bool = false
    @AppStorage(Prefs.notifyDifficulty) private var notifyDifficulty: Bool = false
    @AppStorage(Prefs.priceMoveAlert) private var priceMoveAlert: Bool = false
    @AppStorage(Prefs.priceMovePercent) private var priceMovePercent: Int = 3
    @AppStorage(Prefs.priceAboveAlert) private var priceAboveAlert: Bool = false
    @AppStorage(Prefs.priceAboveTarget) private var priceAboveTarget: Int = 120_000
    @AppStorage(Prefs.priceBelowAlert) private var priceBelowAlert: Bool = false
    @AppStorage(Prefs.priceBelowTarget) private var priceBelowTarget: Int = 80_000
    @AppStorage(Prefs.alertCooldown) private var alertCooldown: Int = 120
    @AppStorage(Prefs.addressAlert) private var addressAlert: Bool = false
    @AppStorage(Prefs.confirmAlert) private var confirmAlert: Bool = true
    @AppStorage(Prefs.newsAlert) private var newsAlert: Bool = false
    @AppStorage(Prefs.newsAlertPerHour) private var newsAlertPerHour: Int = 3
    @AppStorage(Prefs.feeDropAlert) private var feeDropAlert: Bool = false
    @AppStorage(Prefs.feeDropTarget) private var feeDropTarget: Int = 1
    @AppStorage(Prefs.highFeeAlert) private var highFeeAlert: Bool = false
    @AppStorage(Prefs.highFeeThreshold) private var highFeeThreshold: Int = 50
    @AppStorage(Prefs.newsInNotch) private var newsInNotch: Bool = true

    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.feeDisplay) private var feeDisplay: String = "fastest"
    @AppStorage(Prefs.feeContextOn) private var feeContextOn: Bool = true
    @AppStorage(Prefs.currency) private var currency: String = "USD"
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false
    @AppStorage(Prefs.refreshSeconds) private var refreshSeconds: Int = 60
    @AppStorage(Prefs.hudAdvanced) private var hudAdvanced: Bool = false
    @AppStorage(Prefs.notchHoverOpen) private var notchHover: Bool = false
    @AppStorage(Prefs.appearance) private var appearance: String = "auto"
    @AppStorage(Prefs.hudSize) private var hudSize: String = "normal"
    /// Order and visibility read from one stored string, so every row is a view of
    /// the same value instead of a separate boolean that can drift.
    @AppStorage(Prefs.menuLayout) private var menuLayout: String = ""

    private var entries: [MenuEntry] {
        MenuLayout.decode(
            menuLayout.isEmpty ? nil : menuLayout,
            legacy: { UserDefaults.standard.bool(forKey: $0.prefKey) }
        )
    }

    private func rowBinding(_ entry: MenuEntry) -> Binding<Bool> {
        Binding(
            get: { entries.first(where: { $0.segment == entry.segment })?.isOn ?? entry.isOn },
            set: { setShown(entry.segment, $0) }
        )
    }

    private func setShown(_ segment: MenuSegment, _ on: Bool) {
        var list = entries
        guard let index = list.firstIndex(where: { $0.segment == segment }) else { return }
        list[index].isOn = on
        menuLayout = MenuLayout.encode(list)
    }

    /// Says when the feed last answered, so "no headlines" can be told apart from
    /// "not fetched yet" or "the feed is down".
    private var newsStatus: String {
        if news.isFetching { return "Fetching\u{2026}" }
        if let error = news.lastError { return error }
        guard let last = news.lastFetch else { return "Not fetched yet" }
        let count = news.items.count
        return "Last fetch " + Fmt.ago(last) + " \u{00B7} " + String(count) + (count == 1 ? " headline" : " headlines")
    }

    private func move(_ segment: MenuSegment, by offset: Int) {
        var list = entries
        guard let index = list.firstIndex(where: { $0.segment == segment }) else { return }
        let target = index + offset
        guard target >= 0, target < list.count else { return }
        list.swapAt(index, target)
        menuLayout = MenuLayout.encode(list)
    }

    var body: some View {
        ScrollView {
            content
        }
        .frame(width: width, height: 470)
        .onAppear {
            launch.refresh()
            // First run after the switch to a single layout key: adopt whatever the
            // old booleans said, once.
            if menuLayout.isEmpty { menuLayout = MenuLayout.encode(entries) }
        }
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
        .onChange(of: appearance) { _ in
            NotificationCenter.default.post(name: .macbitAppearance, object: nil)
        }
        .onChange(of: hudSize) { _ in
            // The panel frame does not follow the SwiftUI content width, so it has
            // to be re-measured explicitly after the new width has been laid out.
            NotificationCenter.default.post(name: .macbitLayout, object: nil)
        }
        .onChange(of: newsAlert) { value in
            if value { alerts.request() }
        }
        .onChange(of: priceAboveAlert) { value in
            if value { alerts.request(); store.refresh(scope: .all) }
        }
        .onChange(of: priceBelowAlert) { value in
            if value { alerts.request(); store.refresh(scope: .all) }
        }
        .onChange(of: feeContextOn) { _ in
            store.refreshWeeklyFeesIfNeeded(force: true)
        }
        .onChange(of: confirmAlert) { _ in
            addresses.startIfNeeded()
        }
        .onChange(of: addressAlert) { value in
            if value { alerts.request() }
            addresses.startIfNeeded()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            preview

            SectionHeader(text: "NOTCH HUD")

            settingRow("Appearance") {
                Picker("", selection: $appearance) {
                    Text("Auto").tag("auto")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
            }

            settingRow("Size") {
                Picker("", selection: $hudSize) {
                    Text("Normal").tag("normal")
                    Text("Big").tag("big")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 130)
            }
            Text(hudSize == "big"
                 ? "Wider HUD, larger type, taller charts."
                 : "The compact HUD.")
                .font(Theme.axis)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            settingRow("Advanced view") {
                Toggle("", isOn: $hudAdvanced)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            settingRow("Open on hover") {
                Toggle("", isOn: $notchHover)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            Text("One surface: the notch HUD. A click on the menu bar item opens it, a click anywhere else closes it. Advanced adds the two 4h charts, the news ticker and the headline list; basic is the numbers alone. Leave hover off and the HUD only appears when you ask for it.")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            SectionHeader(text: "MENU BAR ITEMS")

            VStack(alignment: .leading, spacing: 5) {
                ForEach(entries) { entry in
                    HStack(spacing: 6) {
                        Toggle("", isOn: rowBinding(entry))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                        Text(entry.segment.title)
                            .font(Theme.body)
                            .contentShape(Rectangle())
                            .onTapGesture { setShown(entry.segment, !entry.isOn) }
                        Spacer(minLength: 4)
                        IconButton(symbol: "chevron.up", help: "Move left", size: 11) {
                            move(entry.segment, by: -1)
                        }
                        .disabled(entries.first?.segment == entry.segment)
                        IconButton(symbol: "chevron.down", help: "Move right", size: 11) {
                            move(entry.segment, by: 1)
                        }
                        .disabled(entries.last?.segment == entry.segment)
                    }
                }
            }

            Text("Order runs left to right in the menu bar.")
                .font(Theme.caption)
                .foregroundStyle(.secondary)

            Divider()

            SectionHeader(text: "NOTIFICATIONS")

            VStack(alignment: .leading, spacing: 6) {
                CheckToggle(title: "New block found", isOn: $notifyNewBlock)
                CheckToggle(title: "Difficulty adjustment", isOn: $notifyDifficulty)
                eventRow("Price move", isOn: $priceMoveAlert) {
                    numberField($priceMovePercent, width: 28)
                    unit("% / hour")
                }
                eventRow("Price above", isOn: $priceAboveAlert) {
                    numberField($priceAboveTarget, width: 66)
                    unit(currency)
                }
                eventRow("Price below", isOn: $priceBelowAlert) {
                    numberField($priceBelowTarget, width: 66)
                    unit(currency)
                }
                HStack(spacing: 6) {
                    Text("Repeat no faster than")
                        .font(Theme.rowLabel)
                    Spacer(minLength: 2)
                    numberField($alertCooldown, width: 38)
                    unit("min")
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
                eventRow("Confirmed in block", isOn: $confirmAlert) {
                    EmptyView()
                }
                eventRow("New headline", isOn: $newsAlert) {
                    numberField($newsAlertPerHour, width: 34)
                    unit("per hour")
                }
                Text("One banner per new article. Set the hourly ceiling to taste \u{2014} 0 means no ceiling.")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.checkbox)
            .font(Theme.body)

            HStack(spacing: 8) {
                if alerts.denied {
                    Text("Blocked in System Settings \u{203A} Notifications")
                        .font(Theme.micro)
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
                Button("Send test") { alerts.test() }
                    .font(Theme.rowLabel)
            }

            Divider()

            SectionHeader(text: "WATCHED ADDRESSES")

            HStack(spacing: 5) {
                TextField("address", text: $draft.address)
                    .textFieldStyle(.roundedBorder)
                    .font(Theme.rowLabel)
                TextField("label", text: $draft.label)
                    .textFieldStyle(.roundedBorder)
                    .font(Theme.rowLabel)
                    .frame(width: 70)
                Button("Add") {
                    addresses.add(draft.address, label: draft.label)
                    draft.address = ""
                    draft.label = ""
                }
                .font(Theme.rowLabel)
            }

            if addresses.addresses.isEmpty {
                Text("Add an address to watch it for transactions.")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(addresses.addresses) { item in
                    HStack(spacing: 6) {
                        Text(item.label)
                            .font(Theme.rowLabel)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(balanceText(item.address))
                            .font(Theme.rowLabel)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        IconButton(symbol: "xmark.circle.fill", help: "Stop watching", size: 11) {
                            addresses.remove(item.address)
                        }
                    }
                }
            }

            if let error = addresses.lastError {
                Text(error)
                    .font(Theme.micro)
                    .foregroundStyle(.orange)
            }

            Divider()

            SectionHeader(text: "NOTCH NEWS")

            CheckToggle(title: "Bitcoin Magazine headlines", isOn: $newsInNotch)

            HStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    Text(newsStatus)
                        .font(Theme.caption)
                        .foregroundStyle(news.lastError == nil ? Color.secondary : Color.orange)
                }
                Spacer(minLength: 4)
                Button(news.isFetching ? "Fetching\u{2026}" : "Fetch now") {
                    news.refresh()
                }
                .font(Theme.caption)
                .disabled(news.isFetching)
            }

            Divider()

            settingRow("Fee display") {
                Picker("", selection: $feeDisplay) {
                    Text("Fastest only").tag("fastest")
                    Text("All (L M H)").tag("all")
                }
                .labelsHidden()
                .frame(width: 130)
            }

            CheckToggle(title: "Fee context (past week)", isOn: $feeContextOn)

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
                .font(Theme.caption)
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

            CheckToggle(title: "Price shown in sats per \(currency)", isOn: $satsMode)

            Divider()

            SectionHeader(text: "STARTUP")

            CheckToggle(title: "Launch at login", isOn: Binding(
                get: { launch.enabled },
                set: { launch.set($0) }
            ))

            if let error = launch.error {
                Text(error)
                    .font(Theme.micro)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Registers MacRabbit as a login item, so it starts with macOS. The switch mirrors System Settings \u{203A} General \u{203A} Login Items.")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.insetWide)
        .padding(.vertical, 12)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(text: "MENU BAR NOW")
            Text(LabelBuilder.text(store: store, prefs: LabelPrefs.current()))
                .font(Theme.rowLabel)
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
            Text(label).font(Theme.rowLabel)
            Spacer(minLength: 8)
            content()
        }
    }

    private func eventRow<Content: View>(
        _ title: String,
        isOn: Binding<Bool>,
        @ViewBuilder trailing: () -> Content
    ) -> some View {
        HStack(spacing: 6) {
            CheckToggle(title: title, isOn: isOn)
            Spacer(minLength: 2)
            trailing()
        }
        .font(Theme.body)
    }

    private func numberField(_ value: Binding<Int>, width: CGFloat) -> some View {
        TextField("", value: value, format: .number)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(Theme.rowLabel)
            .frame(width: width)
    }

    private func unit(_ text: String) -> some View {
        Text(text)
            .font(Theme.micro)
            .foregroundStyle(.secondary)
    }

    private func balanceText(_ address: String) -> String {
        guard let stat = addresses.stats[address] else { return "\u{2014}" }
        return Fmt.sats(Int(stat.balanceSats.rounded()))
    }
}
