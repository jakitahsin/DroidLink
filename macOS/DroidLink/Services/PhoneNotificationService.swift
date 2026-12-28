import Foundation

protocol PhoneNotificationReading: Sendable {
    func notifications(of serial: String, using adb: ADBInstallation) async throws -> [PhoneNotification]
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
}
