import Foundation
import Synchronization

struct ProcessOutput: Equatable, Sendable {
    let exitCode: Int32
    let data: Data
    let standardError: String

    var standardOutput: String { String(decoding: data, as: UTF8.self) }
}

extension ProcessOutput {
    init(exitCode: Int32, standardOutput: String, standardError: String) {
        self.init(exitCode: exitCode, data: Data(standardOutput.utf8), standardError: standardError)
    }
}

enum ProcessRunnerError: LocalizedError, Equatable {
    case couldNotLaunch(String)
    case timedOut(seconds: Int)

    var errorDescription: String? {
        switch self {
        case .couldNotLaunch(let reason): "The program could not be started. \(reason)"
        case .timedOut(let seconds): "The program did not respond within \(seconds) seconds."
        }
    }
}

protocol ProcessRunning: Sendable {
    func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessOutput
}

/// Runs a program directly, without a shell, so arguments are never interpreted as commands.
struct ProcessRunner: ProcessRunning {
    func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessOutput {
        try Task.checkCancellation()

        // Output goes to files rather than pipes. ADB can leave a background server running that
        // keeps a pipe open, and waiting for that pipe to close would hang forever.
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "DroidLink-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let outputFile = folder.appending(path: "stdout")
        let errorFile = folder.appending(path: "stderr")
        try Data().write(to: outputFile)
        try Data().write(to: errorFile)
        let outputHandle = try FileHandle(forWritingTo: outputFile)
        let errorHandle = try FileHandle(forWritingTo: errorFile)
        defer {
            try? outputHandle.close()
            try? errorHandle.close()
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outputHandle
        process.standardError = errorHandle

        let running = RunningProcess(process)
        let timeoutTask = Task {
            try await Task.sleep(for: timeout)
            await running.stop(becauseOfTimeout: true)
        }
        defer { timeoutTask.cancel() }

        let exitCode = try await withTaskCancellationHandler {
            try await running.launchAndWait()
        } onCancel: {
            Task { await running.stop(becauseOfTimeout: false) }
        }

        if running.didTimeOut {
            throw ProcessRunnerError.timedOut(seconds: Int(timeout.components.seconds))
        }
        try Task.checkCancellation()

        return ProcessOutput(
            exitCode: exitCode,
            data: try Data(contentsOf: outputFile),
            standardError: String(decoding: try Data(contentsOf: errorFile), as: UTF8.self)
        )
    }
}

/// Guards launch and stop with one lock, because terminating a process that has not
/// launched raises an exception.
private final class RunningProcess: Sendable {
    private struct Status {
        var stopRequested = false
        var timedOut = false
    }

    private let process: Process
    private let status = Mutex(Status())

    init(_ process: Process) {
        self.process = process
    }

    var didTimeOut: Bool { status.withLock { $0.timedOut } }

    func launchAndWait() async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            let failure: (any Error)? = status.withLock { status in
                if status.stopRequested { return CancellationError() }
                do {
                    try process.run()
                    return nil
                } catch {
                    return ProcessRunnerError.couldNotLaunch(error.localizedDescription)
                }
            }
            // The termination handler is never called when the launch fails.
            if let failure { continuation.resume(throwing: failure) }
        }
    }

    func stop(becauseOfTimeout: Bool) async {
        status.withLock { status in
            status.stopRequested = true
            guard process.isRunning else { return }
            status.timedOut = becauseOfTimeout
            process.terminate()
        }
        // Force the exit if the program ignores the polite request.
        try? await Task.sleep(for: .seconds(1))
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}
