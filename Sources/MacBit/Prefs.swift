import Foundation

/// UserDefaults keys + the registered defaults. Every view reads the same keys
/// through @AppStorage so a toggle in the panel updates the menu bar instantly.
extension Notification.Name {
    /// Posted the moment the appearance switch moves, so the panel can set its
    /// NSAppearance and redraw without waiting for the next event or the async
    /// UserDefaults change notification.
    static let macbitAppearance = Notification.Name("MacBitAppearanceChanged")
    /// Posted when the HUD size changes; the panel frame is ours, not SwiftUI's.
    static let macbitLayout = Notification.Name("MacBitLayoutChanged")
}

enum Prefs {
    static let showHeight = "showHeight"
    static let showFee = "showFee"
    static let showPrice = "showPrice"
    static let showChange = "showChange"
    static let showHalving = "showHalving"
    static let showDifficulty = "showDifficulty"
    static let showMempool = "showMempool"
    static let feeTier = "feeTier"
    /// "fastest" (one tier) or "all" (low / med / high from mempool.space).
    static let feeDisplay = "feeDisplay"
    /// Show whether the current fee is cheap or dear against the past week.
    static let feeContextOn = "feeContextOn"
    static let currency = "currency"
    static let satsMode = "satsMode"
    static let refreshSeconds = "refreshSeconds"
    /// "menu" (status item only), "notch" (hover panel only), "both".
    static let displayMode = "displayMode"
    /// Comma separated MenuSegment raw values, in display order.
    static let menuOrder = "menuOrder"
    /// Order and visibility together: "height:1,fee:0". Supersedes menuOrder.
    static let menuLayout = "menuLayout"

    // Notifications
    static let notifyNewBlock = "notifyNewBlock"
    static let notifyDifficulty = "notifyDifficulty"
    static let priceMoveAlert = "priceMoveAlert"
    static let priceMovePercent = "priceMovePercent"
    /// Absolute targets: fire on a crossing, one notification per crossing.
    static let priceAboveAlert = "priceAboveAlert"
    static let priceAboveTarget = "priceAboveTarget"
    static let priceBelowAlert = "priceBelowAlert"
    static let priceBelowTarget = "priceBelowTarget"
    /// Minimum minutes between two notifications from the same rule.
    static let alertCooldown = "alertCooldown"
    static let addressAlert = "addressAlert"
    /// Second alert for an address: when a pending transaction confirms.
    static let confirmAlert = "confirmAlert"
    /// One notification per new headline. Off by default: the feed posts often
    /// enough that this buries the alerts that matter. Capped in NewsStore.
    static let newsAlert = "newsAlert"
    /// Banners allowed per hour before headline notifications go quiet. 0 = no limit.
    static let newsAlertPerHour = "newsAlertPerHour"
    /// The HUD has two densities rather than two surfaces: numbers only, or numbers
    /// plus charts, news and the headline list.
    static let hudAdvanced = "hudAdvanced"

    /// The bundle identifier changed away from com.nixonshock.MacBit so macOS would
    /// stop serving the old cached notification icon for this app. Preferences are
    /// copied across once, on first launch under the new identity.
    static let legacyBundle = "com.nixonshock.MacBit"
    static let migratedLegacy = "migratedLegacyDefaults"

    static func migrateFromLegacyBundle() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: migratedLegacy) else { return }
        guard let old = UserDefaults(suiteName: legacyBundle) else { return }
        for (key, value) in old.persistentDomain(forName: legacyBundle) ?? [:] {
            if defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: migratedLegacy)
    }
    /// Hovering the notch is opt-in. A panel that appears whenever the pointer crosses
    /// the top of the screen is a panel that interrupts.
    static let notchHoverOpen = "notchHoverOpen"
    /// "auto" follows the system, "light" and "dark" pin the HUD.
    static let appearance = "appearance"
    /// "normal" or "big": a wider HUD with a larger type ramp, so more of the
    /// panel is readable without leaning in.
    static let hudSize = "hudSize"
    static let watchedAddresses = "watchedAddresses"
    static let feeDropAlert = "feeDropAlert"
    static let feeDropTarget = "feeDropTarget"
    static let highFeeAlert = "highFeeAlert"
    static let highFeeThreshold = "highFeeThreshold"

    // Notch news
    static let newsInNotch = "newsInNotch"
    /// Whether the notch news area was left expanded (all five headlines).
    static let newsExpanded = "newsExpanded"
    /// Chart zoom states, remembered so the notch opens the way it was left.
    static let feeChartExpanded = "feeChartExpanded"
    static let priceChartExpanded = "priceChartExpanded"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            showHeight: true,
            showFee: true,
            showPrice: true,
            showChange: false,
            showHalving: true,
            showDifficulty: false,
            showMempool: false,
            feeTier: "fastest",
            feeDisplay: "fastest",
            feeContextOn: true,
            currency: "USD",
            satsMode: false,
            refreshSeconds: 60,
            displayMode: "notch",
            menuOrder: "height,fee,price,halving,change,difficulty,mempool",
            notifyNewBlock: false,
            notifyDifficulty: false,
            priceMoveAlert: false,
            priceMovePercent: 3,
            priceAboveAlert: false,
            priceAboveTarget: 120_000,
            priceBelowAlert: false,
            priceBelowTarget: 80_000,
            alertCooldown: 120,
            addressAlert: false,
            confirmAlert: true,
            newsAlert: false,
            newsAlertPerHour: 3,
            hudAdvanced: false,
            notchHoverOpen: false,
            appearance: "auto",
            feeDropAlert: false,
            feeDropTarget: 1,
            highFeeAlert: false,
            highFeeThreshold: 50,
            newsInNotch: true,
            newsExpanded: false,
            feeChartExpanded: false,
            priceChartExpanded: false
        ])
    }
}
