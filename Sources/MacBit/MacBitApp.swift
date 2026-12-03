import SwiftUI

@main
struct MacBitApp: App {
    @StateObject private var store = StatsStore()

    init() {
        Prefs.registerDefaults()
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: store)
        } label: {
            MenuLabelView(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}
