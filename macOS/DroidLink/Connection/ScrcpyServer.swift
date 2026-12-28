import Foundation

enum ScrcpyServerError: LocalizedError, Equatable {
    case missingFile
    case didNotStart(String)

    var errorDescription: String? {
        switch self {
        case .missingFile: "A part of DroidLink is missing. Install the app again."
        case .didNotStart(let reason): "The phone did not start mirroring. \(reason)"
        }
    }
}

protocol MirroringStarting: Sendable {
    func start(serial: String, options: MirroringOptions, using adb: ADBInstallation) async throws -> ScrcpyConnection
}

protocol ClipboardConnecting: Sendable {
    /// Reports text copied on the phone. Always ends by throwing: a lost connection, or cancellation.
    func watchClipboard(serial: String, using adb: ADBInstallation, onCopy: @escaping @Sendable (String) async -> Void) async throws
}

/// The open streams of one running server.
struct ScrcpyConnection: Sendable {
    let video: SocketStream
    let audio: SocketStream?
    let control: SocketStream
    let process: BackgroundProcess

    /// The server stops by itself and cleans up on the phone when its streams close.
    func close() {
        video.close()
        audio?.close()
        control.close()
    }
}

/// Copies scrcpy's server to the phone, starts it and connects to it.
struct ScrcpyServer: MirroringStarting {
    /// The server refuses to run when this does not match the bundled file.
    static let version = "5.2"

    /// Every session has its own copy, because the server deletes its file when it ends.
    /// A shared file could disappear while the next session is starting.
    private static func phonePath(_ id: String) -> String { "/data/local/tmp/droidlink-server-\(id).jar" }

    let runner: any ProcessRunning
    var file = Bundle.main.url(forResource: "scrcpy-server", withExtension: nil)

    func start(serial: String, options: MirroringOptions, using adb: ADBInstallation) async throws -> ScrcpyConnection {
        try await launch(serial: serial, options: options.serverArguments, using: adb) { port, process in
            try await connect(to: port, process: process, withSound: options.playsSound)
        }
    }

    private func launch<Connection: Sendable>(
        serial: String, options: [String], using adb: ADBInstallation,
        connect: (UInt16, BackgroundProcess) async throws -> Connection
    ) async throws -> Connection {
        guard let file else { throw ScrcpyServerError.missingFile }
        // Separates this session from others on the same phone.
        let id = String(format: "%08x", UInt32.random(in: 1...0x7FFF_FFFF))

        _ = try await run(["push", file.path(percentEncoded: false), Self.phonePath(id)], serial, adb, timeout: .seconds(60))
        // Port 0 lets ADB choose a free port. ADB listens on this Mac only.
        let answer = try await run(["forward", "tcp:0", "localabstract:scrcpy_\(id)"], serial, adb)
        guard let port = UInt16(answer.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ScrcpyServerError.didNotStart(answer)
        }

        let result: Result<Connection, any Error>
        do {
            let process = try BackgroundProcess(adb.executable, arguments: Self.arguments(serial: serial, id: id, options: options))
            result = .success(try await connect(port, process))
        } catch {
            result = .failure(error)
        }
        // Open streams keep working without the tunnel, so it is removed at once and can never
        // be left behind. The separate task also runs when this one was cancelled.
        await Task {
            _ = try? await run(["forward", "--remove", "tcp:\(port)"], serial, adb)
            if case .failure = result { _ = try? await run(["shell", "rm", "-f", Self.phonePath(id)], serial, adb) }
        }.value
        if case .success = result { Task { await removeLeftovers(serial, adb) } }
        return try result.get()
    }

    /// A server that is killed, or cut off by a lost connection, cannot always delete its file.
    /// Files of the last hour may belong to a session that is just starting.
    private func removeLeftovers(_ serial: String, _ adb: ADBInstallation) async {
        _ = try? await run(["shell", "find", "/data/local/tmp", "-maxdepth", "1", "-name", "'droidlink-server-*.jar'",
                            "-ctime", "+60m", "-delete"], serial, adb)
    }

    static func arguments(serial: String, id: String, options: [String]) -> [String] {
        ["-s", serial, "shell", "CLASSPATH=\(phonePath(id))", "app_process", "/",
         "com.genymobile.scrcpy.Server", version, "scid=\(id)"] + options
    }

    private func connect(to port: UInt16, process: BackgroundProcess, withSound: Bool) async throws -> ScrcpyConnection {
        var opened: [SocketStream] = []
        do {
            let video = try await openFirstStream(port: port, process: process)
            opened.append(video)
            // The server expects its streams in exactly this order.
            var audio: SocketStream?
            if withSound {
                audio = try await SocketStream.open(port: port)
                opened.append(audio!)
            }
            let control = try await SocketStream.open(port: port)
            opened.append(control)
            return ScrcpyConnection(video: video, audio: audio, control: control, process: process)
        } catch {
            opened.forEach { $0.close() }
            process.stop()
            throw error
        }
    }

    /// ADB accepts connections before the server is ready, then closes them. The server's
    /// first byte is what proves that it is really there.
    private func openFirstStream(port: UInt16, process: BackgroundProcess) async throws -> SocketStream {
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            guard process.isRunning else {
                throw ScrcpyServerError.didNotStart(Self.reason(in: process.output))
            }
            let stream = try await SocketStream.open(port: port)
            do {
                _ = try await stream.read(1)
                return stream
            } catch {
                stream.close()
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        throw ScrcpyServerError.didNotStart("It took too long to answer.")
    }

    static func reason(in log: String) -> String {
        let lines = log.split(whereSeparator: \.isNewline)
        let line = lines.first { $0.contains("ERROR") } ?? lines.last
        return line.map(String.init) ?? "It stopped without an explanation."
    }

    private func run(_ arguments: [String], _ serial: String, _ adb: ADBInstallation, timeout: Duration = .seconds(10)) async throws -> String {
        let output = try await runner.run(adb.executable, arguments: ["-s", serial] + arguments, timeout: timeout)
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
        return output.standardOutput
    }
}

extension ScrcpyServer: ClipboardConnecting {
    /// Only the clipboard: no picture or sound, and the phone's screen stays as it is.
    static let clipboardArguments = [
        "tunnel_forward=true", "video=false", "audio=false", "clipboard_autosync=true", "power_on=false",
    ]

    func watchClipboard(
        serial: String, using adb: ADBInstallation, onCopy: @escaping @Sendable (String) async -> Void
    ) async throws {
        let (stream, process) = try await launch(serial: serial, options: Self.clipboardArguments, using: adb) { port, process in
            do {
                return (try await openFirstStream(port: port, process: process), process)
            } catch {
                process.stop()
                throw error
            }
        }
        try await withTaskCancellationHandler {
            defer { withExtendedLifetime(process) { stream.close() } }
            _ = try await stream.read(64) // the phone's name
            while true {
                if case .clipboard(let text) = try await PhoneMessage.read(from: stream) { await onCopy(text) }
            }
        } onCancel: {
            // Unblocks the pending read. The server then stops by itself.
            stream.close()
        }
    }
}
