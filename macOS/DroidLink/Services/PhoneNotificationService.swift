import Foundation

protocol PhoneNotificationReading: Sendable {
    func notifications(of serial: String, using adb: ADBInstallation) async throws -> [PhoneNotification]
    /// Returns when a notification appears or disappears, or after a while.
    func waitForChange(on serial: String, using adb: ADBInstallation) async throws
}

struct PhoneNotificationService: PhoneNotificationReading {
    let runner: any ProcessRunning

    func notifications(of serial: String, using adb: ADBInstallation) async throws -> [PhoneNotification] {
        let output = try await runner.run(
            adb.executable, arguments: ["-s", serial, "shell", "dumpsys", "notification", "--noredact"],
            timeout: .seconds(10))
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
        return NotificationParser.parse(output.standardOutput)
    }

    /// Android logs every change. Starting two seconds back covers changes made since the last
    /// look. The phone ends the command itself, so nothing keeps running when the connection drops.
    private static let wait = "timeout 15 logcat -b events -T $(($(date +%s)-2)).0 -m 1 -s notification_enqueue notification_cancel"

    func waitForChange(on serial: String, using adb: ADBInstallation) async throws {
        let output = try await runner.run(adb.executable, arguments: ["-s", serial, "shell", Self.wait], timeout: .seconds(20))
        // 124 means that the time was up.
        guard [0, 124].contains(output.exitCode) else { throw ADBCommandError(output) }
    }
}
