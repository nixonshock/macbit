import AppKit
import SwiftUI
import Combine

/// A borderless panel that can take clicks without activating the app.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Drops a compact dark HUD out of the notch. Shown by polling the mouse position
/// rather than a global event monitor: no Accessibility permission, no event taps,
/// and the show/hide rule is a rectangle test instead of a stream of callbacks.
final class NotchController {
    private let panel: NotchPanel
    private let store: StatsStore
    private let ui = NotchUI()
    private var hoverTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var enabled = false
    private var isShown = false
    private var sleeping = false
    private var lastLayout = Date.distantPast
    /// Clicked open from the status item: sticks until dismissed, instead of
    /// vanishing when the pointer leaves.
    private var pinned = false
    private var outsideMonitor: Any?

    /// Read from the preference rather than fixed: the big layout is 500 pt wide,
    /// and the panel frame is set outside SwiftUI so it cannot grow on its own.
    private var panelWidth: CGFloat { Theme.hudWidth }

    init(store: StatsStore, addresses: AddressStore, news: NewsStore) {
        self.store = store
        let hosting = NSHostingView(rootView: NotchContainer(store: store, ui: ui, addresses: addresses, news: news))
        hosting.autoresizingMask = [.width, .height]

        let created = NotchPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 110),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.contentView = hosting
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        created.isMovable = false
        created.hidesOnDeactivate = false
        created.animationBehavior = .none
        created.isReleasedWhenClosed = false
        panel = created

        // Any notch UI state (settings expanded, news list open) changes the panel
        // height, so re-measure on all of them rather than on one flag.
        ui.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                // Two passes: the first runs before SwiftUI has swapped the
                // subtree (stats <-> settings), so measuring once reports the old
                // content and the panel collapses for a frame. The second pass
                // measures what is actually on screen.
                DispatchQueue.main.async {
                    self?.layout()
                    DispatchQueue.main.async { self?.layout() }
                }
            }
            .store(in: &cancellables)

        applyAppearance()

        NotificationCenter.default.addObserver(
            forName: .macbitAppearance,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyAppearance()
        }

        NotificationCenter.default.addObserver(
            forName: .macbitLayout,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshLayout()
        }
    }

    /// Re-measure after the content width changed. Two passes, because the first
    /// one measures the view at the old width and would keep the panel narrow.
    func refreshLayout() {
        layout()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.layout()
        }
    }

    /// The panel's own appearance has to match the SwiftUI scheme, or AppKit draws
    /// the shadow and the focus ring for the wrong theme.
    func applyAppearance() {
        switch UserDefaults.standard.string(forKey: Prefs.appearance) ?? "auto" {
        case "light":
            panel.appearance = NSAppearance(named: .aqua)
        case "dark":
            panel.appearance = NSAppearance(named: .darkAqua)
        default:
            panel.appearance = nil
        }
        // A non-activating panel is not redrawn until something touches it, so the
        // shadow and any AppKit-drawn chrome would lag behind the SwiftUI colours.
        panel.invalidateShadow()
        panel.contentView?.needsDisplay = true
        panel.displayIfNeeded()
    }

    /// Left click opens the HUD, right click opens it straight on the settings
    /// sheet. Clicking again closes it; so does any click outside.
    func togglePinned(settings: Bool) {
        if pinned && (settings == ui.expanded) {
            unpin()
            return
        }
        pinned = true
        ui.expanded = settings
        show()
        startOutsideMonitor()
    }

    private func unpin() {
        pinned = false
        stopOutsideMonitor()
        hide()
    }

    private func startOutsideMonitor() {
        stopOutsideMonitor()
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            let point = NSEvent.mouseLocation
            guard !self.panel.frame.contains(point) else { return }
            DispatchQueue.main.async { self.unpin() }
        }
    }

    private func stopOutsideMonitor() {
        guard let monitor = outsideMonitor else { return }
        NSEvent.removeMonitor(monitor)
        outsideMonitor = nil
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        if on && !sleeping && hoverEnabled {
            startPolling()
        } else {
            stopPolling()
            if !on { hide() }
        }
    }

    /// Hovering the notch is a preference, not a law. With it off the HUD only opens
    /// from the menu bar item, so nothing appears unasked while the pointer crosses
    /// the top of the screen.
    private var hoverEnabled: Bool {
        UserDefaults.standard.bool(forKey: Prefs.notchHoverOpen)
    }

    func applyHoverSetting() {
        guard enabled, !sleeping, hoverEnabled else {
            stopPolling()
            if !pinned { hide() }
            return
        }
        startPolling()
    }

    /// Display asleep or session locked — keep the mode, stop the polling.
    func setSleeping(_ on: Bool) {
        sleeping = on
        if on {
            stopPolling()
            hide()
        } else if enabled && hoverEnabled {
            startPolling()
        }
    }

    private func startPolling() {
        hoverTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func stopPolling() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    // MARK: - Geometry

    private func targetScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.auxiliaryTopLeftArea != nil }) {
            return notched
        }
        return NSScreen.main
    }

    private func topInset(_ screen: NSScreen) -> CGFloat {
        max(screen.safeAreaInsets.top, 24)
    }

    /// The strip of notch the mouse has to enter to open the panel.
    private func hoverZone(_ screen: NSScreen) -> NSRect {
        var width: CGFloat = 220
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let notchWidth = screen.frame.width - left.width - right.width
            width = max(notchWidth + 60, 220)
        }
        let inset = topInset(screen)
        return NSRect(
            x: screen.frame.midX - width / 2,
            y: screen.frame.maxY - inset,
            width: width,
            height: inset + 4
        )
    }

    private func layout() {
        guard let screen = targetScreen(), let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        let available = screen.visibleFrame.height - 24
        var height = fitting.height > 60 ? fitting.height : 110
        // A ScrollView-hosted settings sheet can measure short before it has been
        // laid out; falling back to a fixed height keeps it on screen instead of
        // collapsing the panel and tripping the hover-out hide.
        if ui.expanded && height < 380 { height = 540 }
        // Never taller than the screen: the footer carries Settings and Quit, and a
        // clipped footer is unreachable, not merely ugly.
        let wanted = height
        height = min(max(height, 60), available)
        if wanted > available { NSLog("MacRabbit: content %.0fpt clamped to %.0fpt", wanted, available) }
        let inset = topInset(screen)
        let frame = NSRect(
            x: screen.frame.midX - panelWidth / 2,
            y: screen.frame.maxY - inset - height,
            width: panelWidth,
            height: height
        )
        panel.setFrame(frame, display: true)
        lastLayout = Date()
    }

    // MARK: - Show / hide

    private func poll() {
        guard enabled, hoverEnabled, let screen = targetScreen() else { return }
        let mouse = NSEvent.mouseLocation
        if hoverZone(screen).contains(mouse) {
            show()
        } else if isShown && !pinned && !panel.frame.contains(mouse) {
            // Grace period: a state change can move or resize the panel between
            // two polls, and hiding on that frame would undo the click that
            // caused it.
            guard Date().timeIntervalSince(lastLayout) > 0.8 else { return }
            hide()
        }
    }

    private func show() {
        guard !isShown else { return }
        store.refreshIfStale()
        layout()
        panel.orderFrontRegardless()
        isShown = true
        // SwiftUI only settles its final size once the window is on screen.
        layout()
    }

    private func hide() {
        guard isShown else { return }
        panel.orderOut(nil)
        isShown = false
        pinned = false
        stopOutsideMonitor()
        // Only the settings sheet collapses on hover-out; the news expansion is a
        // remembered preference, so it is left exactly as the user set it.
        if ui.expanded { ui.expanded = false }
    }
}
