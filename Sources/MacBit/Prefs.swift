import Foundation

/// UserDefaults keys + the registered defaults. Every view reads the same keys
/// through @AppStorage so a toggle in the panel updates the menu bar instantly.
enum Prefs {
    static let showHeight = "showHeight"
    static let showFee = "showFee"
    static let showPrice = "showPrice"
    static let showChange = "showChange"
    static let showHalving = "showHalving"
    static let showDifficulty = "showDifficulty"
    static let showMempool = "showMempool"
    static let feeTier = "feeTier"
    static let currency = "currency"
    static let satsMode = "satsMode"
    static let refreshSeconds = "refreshSeconds"
    /// "menu" (status item only), "notch" (hover panel only), "both".
    static let displayMode = "displayMode"
    static let notifyNewBlock = "notifyNewBlock"
    static let notifyDifficulty = "notifyDifficulty"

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
            currency: "USD",
            satsMode: false,
            refreshSeconds: 60,
            displayMode: "menu",
            notifyNewBlock: false,
            notifyDifficulty: false
        ])
    }
}
