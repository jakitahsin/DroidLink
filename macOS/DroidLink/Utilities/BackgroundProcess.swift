import Foundation

/// A program that keeps running until it is stopped, such as the server on the phone.
final class BackgroundProcess: Sendable {
    private let process: Process
    private let log: URL

    /// Starts the program directly, without a shell on this Mac.
    init(_ executable: URL, arguments: [String]) throws {
        // Output goes to a file for the same reason as in `ProcessRunner`.
        log = FileManager.default.temporaryDirectory.appending(path: "DroidLink-\(UUID().uuidString).log")
        try Data().write(to: log)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }

        process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        do {
            try process.run()
        } catch {
            try? FileManager.default.removeItem(at: log)
            throw ProcessRunnerError.couldNotLaunch(error.localizedDescription)
        }
    }

    deinit { stop() }

    var isRunning: Bool { process.isRunning }

    var output: String {
        (try? String(decoding: Data(contentsOf: log), as: UTF8.self)) ?? ""
    }

    func stop() {
        if process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at: log)
    }
}
