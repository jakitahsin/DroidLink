import Foundation
import Synchronization

protocol DeviceConnecting: Sendable {
    func connect(to address: DeviceAddress, using adb: ADBInstallation) async throws
    func disconnect(serial: String, using adb: ADBInstallation) async throws
    /// Makes sure that ADB can reach the network before a phone is asked to pair.
    func prepareForPairing(using adb: ADBInstallation) async
    /// Returns the name under which the paired phone announces itself.
    func pair(with address: DeviceAddress, password: String, using adb: ADBInstallation) async throws -> String
}

struct DeviceConnectionService: DeviceConnecting {
    let runner: any ProcessRunning
    private let lastRestart = LastRestart()

    init(runner: any ProcessRunning) {
        self.runner = runner
    }

    func connect(to address: DeviceAddress, using adb: ADBInstallation) async throws {
        var output = try await runConnect(address, adb)
        if output.standardOutput.contains("No route to host") || output.standardError.contains("No route to host"),
           lastRestart.isLongAgo, await restartUnusedServer(using: adb) {
            output = try await runConnect(address, adb)
        }
        // `adb connect` can exit with 0 even when it fails, so its message has to be checked too.
        let message = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard output.exitCode == 0,
              message.hasPrefix("connected to") || message.hasPrefix("already connected to") else {
            throw ADBCommandError(output)
        }
    }

    private func runConnect(_ address: DeviceAddress, _ adb: ADBInstallation) async throws -> ProcessOutput {
        try await runner.run(adb.executable, arguments: ["connect", address.description], timeout: .seconds(20))
    }

    func disconnect(serial: String, using adb: ADBInstallation) async throws {
        let output = try await runner.run(
            adb.executable, arguments: ["disconnect", serial], timeout: .seconds(10))
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
    }

    func prepareForPairing(using adb: ADBInstallation) async {
        _ = await restartUnusedServer(using: adb)
    }

    func pair(with address: DeviceAddress, password: String, using adb: ADBInstallation) async throws -> String {
        let output = try await runner.run(
            adb.executable, arguments: ["pair", address.description, password], timeout: .seconds(30))
        guard output.exitCode == 0,
              let match = output.standardOutput.firstMatch(of: /Successfully paired to .*\[guid=([^\]]+)\]/) else {
            throw ADBCommandError(output)
        }
        return String(match.1)
    }

    /// ADB keeps one server running in the background. macOS allows it to use the local network
    /// only through the app that started it, so a server that outlives that app can no longer
    /// reach any phone. A server started by DroidLink can. Never interrupts a connected device.
    private func restartUnusedServer(using adb: ADBInstallation) async -> Bool {
        guard let devices = try? await DeviceDiscoveryService(runner: runner).devices(using: adb),
              !devices.contains(where: { $0.state == .connected }) else { return false }
        lastRestart.update()
        _ = try? await runner.run(adb.executable, arguments: ["kill-server"], timeout: .seconds(10))
        let started = try? await runner.run(adb.executable, arguments: ["start-server"], timeout: .seconds(20))
        return started?.exitCode == 0
    }
}

/// Keeps a phone that is really out of reach from restarting ADB again and again.
private final class LastRestart: Sendable {
    private let time = Mutex<ContinuousClock.Instant?>(nil)

    var isLongAgo: Bool { time.withLock { $0.map { ContinuousClock.now - $0 > .seconds(60) } ?? true } }

    func update() { time.withLock { $0 = .now } }
}
