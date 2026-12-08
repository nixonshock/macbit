import Foundation
import UserNotifications
import AppKit

/// Thin wrapper over UNUserNotificationCenter. Everything is local — no push
/// service, no token, no server — so this works with an ad-hoc signed build. A
/// bare executable (swift run) has no bundle identifier and the notification
/// centre throws, so every entry point bails out first.
final class Alerts: ObservableObject {
    static let shared = Alerts()

    @Published private(set) var denied = false

    private var bundled: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    /// Ask once, when the user turns a notification on. The system only shows the
    /// prompt the first time; afterwards this just refreshes `denied`.
    func request() {
        guard bundled else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                self.denied = !granted
            }
        }
    }

    func post(title: String, body: String) {
        guard bundled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    func postTest() {
        post(title: "MacRabbit notifications work", body: "This is what a new block will look like.")
    }

    /// One tap from settings: ask for permission, then prove it works. Waiting for
    /// a real block to find out the permission was denied is a bad test.
    func test() {
        guard bundled else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                self.denied = !granted
                if granted {
                    self.postTest()
                }
            }
        }
    }
}
