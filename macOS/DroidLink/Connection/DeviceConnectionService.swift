import Foundation

protocol DeviceConnecting: Sendable {
    func connect(to address: DeviceAddress, using adb: ADBInstallation) async throws
    func disconnect(serial: String, using adb: ADBInstallation) async throws
}

struct DeviceConnectionService: DeviceConnecting {
    let runner: any ProcessRunning

    func connect(to address: DeviceAddress, using adb: ADBInstallation) async throws {
        let output = try await runner.run(
            adb.executable, arguments: ["connect", address.description], timeout: .seconds(20))
        // `adb connect` can exit with 0 even when it fails, so its message has to be checked too.
        let message = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard output.exitCode == 0,
              message.hasPrefix("connected to") || message.hasPrefix("already connected to") else {
            throw ADBCommandError(output)
        }
    }

    func disconnect(serial: String, using adb: ADBInstallation) async throws {
        let output = try await runner.run(
            adb.executable, arguments: ["disconnect", serial], timeout: .seconds(10))
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
    }
}
