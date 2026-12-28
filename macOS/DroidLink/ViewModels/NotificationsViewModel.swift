import Foundation
import Observation

/// Copies new phone notifications to the Mac while the setting is on.
@MainActor
@Observable
final class NotificationsViewModel {
    /// True when macOS refused permission to show notifications.
    private(set) var isBlocked = false

    @ObservationIgnored private let reader: any PhoneNotificationReading
    @ObservationIgnored private let center: any NotificationShowing
    @ObservationIgnored private var known: [String: Set<PhoneNotification>] = [:]

    init(reader: any PhoneNotificationReading, center: any NotificationShowing) {
        self.reader = reader
        self.center = center
    }

    func start() async {
        known = [:]
        isBlocked = await !center.requestPermission()
    }

    func check(_ serials: [String], using adb: ADBInstallation) async {
        known = known.filter { serials.contains($0.key) }
        for serial in serials {
            guard let current = try? await reader.notifications(of: serial, using: adb), !Task.isCancelled else { continue }
            // The first look only records what is already there, so old notifications do not all appear at once.
            if let known = known[serial] {
                for notification in current where !known.contains(notification) {
                    center.show(notification, from: serial)
                }
            }
            known[serial] = Set(current)
        }
    }
}
