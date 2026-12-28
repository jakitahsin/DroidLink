import Foundation

enum ADBLocatorError: LocalizedError, Equatable {
    case notInstalled
    case invalidCustomPath(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "ADB was not found on this Mac."
        case .invalidCustomPath(let path):
            "The ADB file chosen in Settings does not work: \(path)"
        }
    }
}

protocol ADBLocating: Sendable {
    func locate(customPath: String?) async throws -> ADBInstallation
}

/// Finds ADB and proves that it works by running `adb version`.
struct ADBLocator: ADBLocating {
    let runner: any ProcessRunning
    var environment = ProcessInfo.processInfo.environment
    var homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    func locate(customPath: String?) async throws -> ADBInstallation {
        // A path the user chose is never silently replaced by another copy of ADB.
        if let customPath {
            guard let installation = try await verify(URL(filePath: customPath)) else {
                throw ADBLocatorError.invalidCustomPath(customPath)
            }
            return installation
        }
        for candidate in candidates {
            if let installation = try await verify(candidate) { return installation }
        }
        throw ADBLocatorError.notInstalled
    }

    /// Apps opened from Finder do not receive the Terminal's PATH, so the usual
    /// install locations are listed explicitly.
    var candidates: [URL] {
        var sdkFolders = ["ANDROID_HOME", "ANDROID_SDK_ROOT"]
            .compactMap { environment[$0] }
            .filter { !$0.isEmpty }
            .map { URL(filePath: $0, directoryHint: .isDirectory) }
        sdkFolders.append(homeDirectory.appending(path: "Library/Android/sdk", directoryHint: .isDirectory))

        let binFolders = ["/opt/homebrew/bin", "/usr/local/bin"]
            + (environment["PATH"] ?? "").split(separator: ":").map(String.init)

        let all = sdkFolders.map { $0.appending(path: "platform-tools/adb") }
            + binFolders.map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: "adb") }
        var seen = Set<String>()
        return all.filter { seen.insert($0.path(percentEncoded: false)).inserted }
    }

    private func verify(_ executable: URL) async throws -> ADBInstallation? {
        guard FileManager.default.isExecutableFile(atPath: executable.path(percentEncoded: false)) else {
            return nil
        }
        do {
            let output = try await runner.run(executable, arguments: ["version"], timeout: .seconds(10))
            guard output.exitCode == 0,
                  output.standardOutput.contains("Android Debug Bridge") else { return nil }
            let version = output.standardOutput.firstMatch(of: /(?m)^Version ([0-9.]+)/)
            return ADBInstallation(executable: executable, version: version.map { String($0.1) } ?? "Unknown")
        } catch is ProcessRunnerError {
            return nil
        }
    }
}
