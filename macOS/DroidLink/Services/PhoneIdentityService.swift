import Foundation

protocol PhoneIdentifying: Sendable {
    func hardwareID(of serial: String, using adb: ADBInstallation) async -> String?
    func serial(ofPhone hardwareID: String, preferring serial: String, using adb: ADBInstallation) async -> String?
}

/// Recognises a phone after it reconnects, because a wireless phone gets a new port each time.
struct PhoneIdentityService: PhoneIdentifying {
    let runner: any ProcessRunning

    func hardwareID(of serial: String, using adb: ADBInstallation) async -> String? {
        let output = try? await runner.run(
            adb.executable, arguments: ["-s", serial, "shell", "getprop", "ro.serialno"], timeout: .seconds(5))
        guard let output, output.exitCode == 0 else { return nil }
        let id = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    func serial(ofPhone id: String, preferring serial: String, using adb: ADBInstallation) async -> String? {
        let devices = (try? await DeviceDiscoveryService(runner: runner).devices(using: adb)) ?? []
        let ready = devices.filter { $0.state == .connected }.map(\.serial)
        for candidate in ready.filter({ $0 == serial }) + ready.filter({ $0 != serial })
        where await hardwareID(of: candidate, using: adb) == id {
            return candidate
        }
        return nil
    }
}
