import Foundation
import ServiceManagement
import Combine

/// Login item control. The system is the source of truth: the toggle reads
/// `SMAppService`'s status instead of remembering a preference, so it stays
/// honest when the user flips it in System Settings > General > Login Items.
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var error: String?

    init() {
        refresh()
    }

    func refresh() {
        enabled = SMAppService.mainApp.status == .enabled
    }

    func set(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            error = nil
        } catch {
            // Usually means the bundle is not in /Applications, or it is still
            // quarantined — say so instead of silently refusing.
            self.error = "Login item: " + error.localizedDescription
        }
        refresh()
    }
}
