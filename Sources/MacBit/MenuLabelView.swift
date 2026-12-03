import SwiftUI

/// The menu bar label. It reads every setting through @AppStorage so flipping a
/// toggle in the panel re-renders the bar immediately, and re-composes whenever
/// the store publishes a fresh number.
struct MenuLabelView: View {
    @ObservedObject var store: StatsStore

    @AppStorage(Prefs.showHeight) private var showHeight: Bool = true
    @AppStorage(Prefs.showFee) private var showFee: Bool = true
    @AppStorage(Prefs.showPrice) private var showPrice: Bool = true
    @AppStorage(Prefs.showChange) private var showChange: Bool = false
    @AppStorage(Prefs.showHalving) private var showHalving: Bool = true
    @AppStorage(Prefs.showDifficulty) private var showDifficulty: Bool = false
    @AppStorage(Prefs.showMempool) private var showMempool: Bool = false
    @AppStorage(Prefs.feeTier) private var feeTier: String = "fastest"
    @AppStorage(Prefs.currency) private var currency: String = "USD"
    @AppStorage(Prefs.satsMode) private var satsMode: Bool = false

    var body: some View {
        Text(text).monospacedDigit()
    }

    private var text: String {
        var prefs = LabelPrefs()
        prefs.showHeight = showHeight
        prefs.showFee = showFee
        prefs.showPrice = showPrice
        prefs.showChange = showChange
        prefs.showHalving = showHalving
        prefs.showDifficulty = showDifficulty
        prefs.showMempool = showMempool
        prefs.feeTier = feeTier
        prefs.currency = currency
        prefs.satsMode = satsMode
        return LabelBuilder.text(store: store, prefs: prefs)
    }
}
