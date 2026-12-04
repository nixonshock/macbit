import SwiftUI
import AppKit

final class NotchUI: ObservableObject {
    @Published var expanded = false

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

    var body: some View {
        Group {
            if ui.expanded {
                settings
            } else {
                NotchStats(store: store, ui: ui, news: news)
            }
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var settings: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button(action: { ui.expanded = false }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Text("Settings")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            SettingsContent(store: store, addresses: addresses, width: 420)
        }
        .padding(.bottom, 10)
    }
}

struct NotchStats: View {
    @ObservedObject var store: StatsStore
    @ObservedObject var ui: NotchUI
    @ObservedObject var news: NewsStore

    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false
    @AppStorage(Prefs.newsInNotch) private var newsInNotch: Bool = true

    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 0) {
                cell("BLOCK", blockValue, wide: true)
                verticalDivider
                cell("FEE", feeValue, wide: true)
                verticalDivider
                cell("PRICE", priceValue, wide: true)
            }

            HStack(spacing: 0) {
                mini("Halving", halvingValue)
                mini("Mempool", mempoolValue)
                mini("Difficulty", difficultyValue)
            }

            if newsInNotch {
                HStack(spacing: 6) {
                    Button(action: { news.goPrevious() }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Previous headline")

                    Button(action: openCurrentHeadline) {
                        HStack(spacing: 4) {
                            Text("NEWS")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(news.current?.title ?? "Loading headlines\u{2026}")
                                .font(.system(size: 10))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)

                    Button(action: { news.goNext() }) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Next headline")

                    Button(action: { ui.showNewsList.toggle() }) {
                        Image(systemName: ui.showNewsList ? "chevron.up" : "list.bullet")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("All headlines")

                    Button(action: { newsInNotch = false }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Hide news \u{2014} bring it back with the newspaper button below")
                }

                if ui.showNewsList {
                    VStack(alignment: .leading, spacing: 3) {
                        if news.items.isEmpty {
                            Text("No headlines yet.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(news.items) { item in
                                Button(action: { open(item.link) }) {
                                    HStack(spacing: 5) {
                                        Text("\u{2022}")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                        Text(item.title)
                                            .font(.system(size: 10))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }

            HStack(spacing: 6) {
                Text(store.lastUpdated.map { "Updated " + Fmt.ago($0) } ?? "Updating\u{2026}")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if !newsInNotch {
                    Button(action: { newsInNotch = true }) {
                        Image(systemName: "newspaper")
                            .font(.system(size: 12))
                            .frame(width: 22, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show news")
                }
                Button(action: { ui.expanded = true }) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12))
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Settings")
                Button(action: { NSApplication.shared.terminate(nil) }) {
                    Image(systemName: "power")
                        .font(.system(size: 12))
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Quit MacBit")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.09))
            .frame(width: 1, height: 30)
            .padding(.horizontal, 12)
    }

    private func cell(_ label: String, _ value: String, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mini(_ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
            Spacer(minLength: 0)
        }
    }

    // MARK: - Values

    private var blockValue: String {
        guard let block = store.block else { return "\u{2014}" }
        return Fmt.grouped(block.height)
    }

    private var feeValue: String {
        guard let fees = store.fees else { return "\u{2014}" }
        return "\(Bitcoin.tier(fees, feeTier)) sat/vB"
    }

    private var priceValue: String {
        guard let price = store.price else { return "\u{2014}" }
        if satsMode {
            return Fmt.satsPerFiat(price.fiatPerBtc, currency: price.currency)
        }
        return Fmt.fiatValue(price.fiatPerBtc, currency: price.currency)
    }

    private var halvingValue: String {
        guard let block = store.block else { return "\u{2014}" }
        return "\(Bitcoin.halving(next: block.height).daysLeft)d"
    }

    private var mempoolValue: String {
        guard let mempool = store.mempool else { return "\u{2014}" }
        return Fmt.compact(mempool.count)
    }

    private var difficultyValue: String {
        guard let difficulty = store.difficulty else { return "\u{2014}" }
        return Fmt.signedPercent(difficulty.difficultyChange)
    }

    private func open(_ link: String) {
        guard let url = URL(string: link) else { return }
        NSWorkspace.shared.open(url)
    }

    private func openCurrentHeadline() {
        guard let headline = news.current else { return }
        open(headline.link)
    }
}
