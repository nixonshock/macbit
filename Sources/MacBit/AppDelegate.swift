import AppKit
import SwiftUI
import Combine

/// Owns the status item by hand instead of using SwiftUI's MenuBarExtra.
/// MenuBarExtra re-evaluates its label view whenever an @AppStorage value changes,
/// and macOS tears the status item down in the process — which is exactly how the
/// item disappeared when a setting was toggled. An NSStatusItem is only removed
/// when this class says so, so the bar can never vanish on its own.
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store = StatsStore()
    private let addresses = AddressStore()
    private let news = NewsStore()
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var notch: NotchController?
    private var titleTimer: Timer?
    private var lastTitle = ""
    private var outsideMonitor: Any?
    private let panelUI = PanelUI()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSApp.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.title = ""
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            button.target = self
            // Both mouse buttons have to reach us: left opens the chosen surface,
            // right opens settings.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.action = #selector(statusItemClicked(_:))
            button.toolTip = "MacBit"
        }
        statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        // The notch HUD is always dark; a light-mode popover next to it reads as a
        // white box. One visual language means the dialog is dark too.
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.animates = false
        pop.delegate = self
        pop.contentViewController = NSHostingController(
            rootView: PanelView(store: store, addresses: addresses, news: news, ui: panelUI)
        )
        popover = pop

        notch = NotchController(store: store, addresses: addresses, news: news)

        applyDisplayMode()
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
        applyDisplayMode()
    }

    private func updateTitle() {
        let text = LabelBuilder.text(store: store, prefs: LabelPrefs.current())
        guard text != lastTitle else { return }
        lastTitle = text
        statusItem?.button?.title = text
    }

    /// Two surfaces, never both: the popover hangs off the menu bar item and the
    /// notch HUD off the notch, and having both live at once meant they overlapped
    /// and fought for the same corner of the screen. "both" from older builds is
    /// migrated to the notch, then the stored value is rewritten.
    /// The status item is always there and always labelled — the mode only decides
    /// what a click opens: the popover dialog, or the notch HUD. "both" from older
    /// builds is migrated to the notch, then the stored value is rewritten.
    private func applyDisplayMode() {
        var mode = UserDefaults.standard.string(forKey: Prefs.displayMode) ?? "notch"
        if mode != "menu" && mode != "notch" {
            mode = "notch"
            UserDefaults.standard.set(mode, forKey: Prefs.displayMode)
        }
        statusItem?.isVisible = true
        notch?.setEnabled(mode == "notch")
        news.setActive(mode == "notch")
        addresses.startIfNeeded()
    }

    private var displayMode: String {
        let mode = UserDefaults.standard.string(forKey: Prefs.displayMode) ?? "notch"
        return mode == "menu" ? "menu" : "notch"
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        let rightClick = NSApp.currentEvent?.type == .rightMouseUp
        if displayMode == "menu" {
            if rightClick {
                showPopover(settings: true)
            } else if let popover, popover.isShown {
                popover.performClose(nil)
            } else {
                showPopover(settings: panelUI.showSettings)
            }
        } else {
            notch?.togglePinned(settings: rightClick)
        }
    }

    private func showPopover(settings: Bool) {
        guard let popover, let button = statusItem?.button else { return }
        panelUI.showSettings = settings
        // A status-item app is normally not the active app, and .transient only
        // closes on outside clicks while it *is* active — so activate first.
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        startOutsideMonitor()
    }

    /// Belt and braces: close on any mouse down outside the popover, even if the
    /// activation above did not take (another app grabbing focus, a click on the
    /// desktop). Mouse monitors need no special permission.
    private func startOutsideMonitor() {
        stopOutsideMonitor()
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.popover?.performClose(nil)
        }
    }

    private func stopOutsideMonitor() {
        guard let monitor = outsideMonitor else { return }
        NSEvent.removeMonitor(monitor)
        outsideMonitor = nil
    }

    func popoverDidClose(_ notification: Notification) {
        stopOutsideMonitor()
    }
}
