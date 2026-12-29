import Foundation

/// ADB ran but reported a problem.
struct ADBCommandError: LocalizedError, Equatable {
    let message: String

    init(_ output: ProcessOutput) {
        let text = [output.standardError, output.standardOutput]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let text, text.contains(/device '.*' not found|device offline/) {
            message = "The phone is no longer connected."
            return
        }
        if let text, text.contains("No route to host") {
            message = "This Mac could not reach the phone. Check that both use the same Wi-Fi network."
            return
        }
        message = text ?? "ADB stopped with code \(output.exitCode)."
    }

    var errorDescription: String? { message }
}

protocol DeviceDiscovering: Sendable {
    func devices(using adb: ADBInstallation) async throws -> [AndroidDevice]
}

struct DeviceDiscoveryService: DeviceDiscovering {
    let runner: any ProcessRunning

    func devices(using adb: ADBInstallation) async throws -> [AndroidDevice] {
        // The first call can take several seconds because it starts ADB's background server.
        let output = try await runner.run(adb.executable, arguments: ["devices", "-l"], timeout: .seconds(20))
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
        return try ADBDeviceListParser.parse(output.standardOutput)
    }
}
