import Foundation

/// Runs one mirroring connection until it ends.
struct MirroringSession: Sendable {
    enum Event: Equatable, Sendable {
        case pictureSize(width: Int, height: Int)
        case firstFrame
        case clipboard(String)
        case soundUnavailable
    }

    let connection: ScrcpyConnection
    let video: VideoRenderer
    let audio: AudioPlayer

    /// Always ends by throwing: a lost connection, or cancellation.
    func run(onEvent: @escaping @Sendable (Event) async -> Void) async throws {
        try await withTaskCancellationHandler {
            defer { connection.close() }
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask(priority: .userInitiated) { try await readVideo(onEvent) }
                group.addTask { try await readControl(onEvent) }
                if let stream = connection.audio {
                    group.addTask(priority: .userInitiated) { try await readAudio(stream, onEvent) }
                }
                defer { group.cancelAll(); connection.close() }
                while try await group.next() != nil {}
            }
        } onCancel: {
            // Unblocks every pending read.
            connection.close()
        }
        try Task.checkCancellation()
        throw SocketError.closed
    }

    private func readVideo(_ onEvent: @Sendable (Event) async -> Void) async throws {
        let stream = connection.video
        _ = try await stream.read(64) // the phone's name, which ADB already provided
        let codec = try await stream.read(4)
        guard codec == Data("h264".utf8) else { throw ScrcpyProtocolError.unsupportedVideo }
        var hasFrame = false
        while true {
            switch try ScrcpyPacketHeader(await stream.read(ScrcpyPacketHeader.length)) {
            case .session(let width, let height):
                await onEvent(.pictureSize(width: width, height: height))
            case .config(let size):
                try video.configure(with: await stream.read(size))
            case .media(let size, let isKeyFrame):
                if try !video.show(await stream.read(size), isKeyFrame: isKeyFrame) {
                    connection.control.send(ControlMessage.resetVideo.data)
                }
                if !hasFrame {
                    hasFrame = true
                    await onEvent(.firstFrame)
                }
            }
        }
    }

    private func readAudio(_ stream: SocketStream, _ onEvent: @Sendable (Event) async -> Void) async throws {
        // Android 10 and older cannot share sound. The server then sends 0 and the picture continues.
        guard try await stream.read(4) == Data([0, 0x72, 0x61, 0x77]) else {
            await onEvent(.soundUnavailable)
            return
        }
        while true {
            switch try ScrcpyPacketHeader(await stream.read(ScrcpyPacketHeader.length)) {
            case .session: throw ScrcpyProtocolError.invalidData
            case .config(let size): _ = try await stream.read(size)
            case .media(let size, _): audio.play(try await stream.read(size))
            }
        }
    }

    private func readControl(_ onEvent: @Sendable (Event) async -> Void) async throws {
        let stream = connection.control
        while true {
            if case .clipboard(let text) = try await PhoneMessage.read(from: stream) { await onEvent(.clipboard(text)) }
        }
    }
}

/// Something the server reports over the control stream.
enum PhoneMessage {
    case clipboard(String)
    case other

    static func read(from stream: SocketStream) async throws -> PhoneMessage {
        switch try await stream.read(1)[0] {
        case 0:
            let size = Int(try await stream.read(4).bigEndianInteger(at: 0, as: UInt32.self))
            guard size <= 1 << 18 else { throw ScrcpyProtocolError.invalidData }
            return .clipboard(String(decoding: try await stream.read(size), as: UTF8.self))
        case 1:
            _ = try await stream.read(8)
            return .other
        default:
            throw ScrcpyProtocolError.invalidData
        }
    }
}
