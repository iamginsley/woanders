import Foundation
import UserNotifications

/// Messages for people who are not looking at the window.
@MainActor
protocol NotificationService {
    /// Asks for permission the first time, so call it when people use something that notifies.
    func prepare()
    func post(title: String, body: String)
}

/// macOS shows these only while Woanders is in the background, the window says it all otherwise.
struct MacNotificationService: NotificationService {
    func prepare() {
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}

struct SilentNotificationService: NotificationService {
    func prepare() {}
    func post(title: String, body: String) {}
}
