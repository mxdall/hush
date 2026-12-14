import Foundation
import UserNotifications

/// Local notifications. These need no Apple entitlement, so they work on a free
/// signed build. They are only delivered while the app process is alive.
@MainActor
final class Notifier {
    static let shared = Notifier()

    private var asked = false

    func requestPermission() {
        if asked || Session.demoMode { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
