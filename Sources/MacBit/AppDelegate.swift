import AppKit
import SwiftUI
import Combine

/// Owns the status item by hand instead of using SwiftUI's MenuBarExtra.
/// MenuBarExtra re-evaluates its label view whenever an @AppStorage value changes,
/// and macOS tears the status item down in the process — which is exactly how the
/// item disappeared when a setting was toggled. An NSStatusItem is only removed
/// when this class says so, so the bar can never vanish on its own.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = StatsStore()
    private let addresses = AddressStore()
    private let news = NewsStore()
    private var statusItem: NSStatusItem?
    private var notch: NotchController?
    private var titleTimer: Timer?
    private var lastTitle = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before anything reads a preference: first launch under the new bundle id.
        Prefs.migrateFromLegacyBundle()
        Prefs.registerDefaults()
        NSApp.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.title = ""
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            button.target = self
            // Both mouse buttons have to reach us: left opens the HUD, right opens
            // it straight on the settings sheet.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.action = #selector(statusItemClicked(_:))
            button.toolTip = "MacRabbit"
        }
        statusItem = item

        notch = NotchController(store: store, addresses: addresses, news: news)

        applySurface()
        updateTitle()

        if UserDefaults.standard.bool(forKey: Prefs.notifyNewBlock)
            || UserDefaults.standard.bool(forKey: Prefs.notifyDifficulty) {
            Alerts.shared.request()
        }

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateTitle()
        }
        RunLoop.main.add(timer, forMode: .common)
        titleTimer = timer

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(defaultsChanged),
            name: UserDefaults.didChangeNotification,
            object: nil
        )

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemSlept), name: name, object: nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemWoke), name: name, object: nil)
        }
    }

    /// Nothing to poll while the display is off or the session is locked: the
    /// numbers cannot be read, so the requests are pure waste.
    @objc private func systemSlept() {
        store.pause()
        notch?.setSleeping(true)
    }

    @objc private func systemWoke() {
        store.resume()
        notch?.setSleeping(false)
        store.refresh(scope: .needed)
    }

    func applicationWillTerminate(_ notification: Notification) {
        titleTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func defaultsChanged() {
        updateTitle()
        notch?.applyHoverSetting()
        notch?.applyAppearance()
    }

    private func updateTitle() {
        let text = LabelBuilder.text(store: store, prefs: LabelPrefs.current())
        guard text != lastTitle else { return }
        lastTitle = text
        statusItem?.button?.title = text
    }

    /// One surface. The old build could open either a popover hanging off the status
    /// item or the notch HUD, and keeping both meant two code paths, two layouts and
    /// two places for a setting to go missing. The HUD is the app now; density is a
    /// preference inside it, not a second window.
    private func applySurface() {
        statusItem?.isVisible = true
        notch?.setEnabled(true)
        news.setActive(true)
        addresses.startIfNeeded()
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        let rightClick = NSApp.currentEvent?.type == .rightMouseUp
        notch?.togglePinned(settings: rightClick)
    }




}
