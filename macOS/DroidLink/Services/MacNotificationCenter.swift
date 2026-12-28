import Foundation
import UserNotifications

@MainActor
protocol NotificationShowing: AnyObject {
    /// Asks macOS for permission if needed.
    func requestPermission() async -> Bool
    func show(_ notification: PhoneNotification, from serial: String)
}

/// Shows phone notifications in macOS.
@MainActor
final class MacNotificationCenter: NSObject, NotificationShowing {
    /// Called with the phone's serial when a notification is clicked.
    var onOpen: ((String) -> Void)?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func show(_ notification: PhoneNotification, from serial: String) {
        let content = UNMutableNotificationContent()
        content.title = notification.title.isEmpty ? notification.appName : notification.title
        if !notification.title.isEmpty { content.subtitle = notification.appName }
        content.body = notification.text
        content.sound = .default
        content.threadIdentifier = notification.package
        content.userInfo = ["serial": serial]
        // The same identifier replaces the older version of an updated notification.
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: serial + notification.key, content: content, trigger: nil))
    }
}

extension MacNotificationCenter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let serial = response.notification.request.content.userInfo["serial"] as? String else { return }
        await MainActor.run { onOpen?(serial) }
    }
}
