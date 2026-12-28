import Foundation
import Network

enum SocketError: LocalizedError {
    case closed

    var errorDescription: String? { "The connection to the phone was lost." }
}

/// A connection to a port on this Mac that ADB forwards to the phone.
actor SocketStream {
    private nonisolated let connection: NWConnection
    private var buffer = Data()

    private init(_ connection: NWConnection) {
        self.connection = connection
    }

    static func open(port: UInt16) async throws -> SocketStream {
        let options = NWProtocolTCP.Options()
        // Send touches at once instead of collecting them into larger packets.
        options.noDelay = true
        let connection = NWConnection(
            host: .ipv4(.loopback), port: .init(integerLiteral: port),
            using: NWParameters(tls: nil, tcp: options))
        let (states, continuation) = AsyncStream.makeStream(of: NWConnection.State.self)
        connection.stateUpdateHandler = { continuation.yield($0) }
        connection.start(queue: .global(qos: .userInteractive))
        defer { connection.stateUpdateHandler = nil }
        for await state in states {
            switch state {
            case .ready: return SocketStream(connection)
            case .waiting(let error), .failed(let error):
                connection.cancel()
                throw error
            default: continue
            }
        }
        connection.cancel()
        throw CancellationError()
    }

    func read(_ count: Int) async throws -> Data {
        while buffer.count < count {
            buffer.append(try await receive())
        }
        let result = Data(buffer.prefix(count))
        buffer = Data(buffer.dropFirst(count))
        return result
    }

    nonisolated func send(_ data: Data) {
        // A failed send also ends the reading side, which reports the problem.
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    nonisolated func close() {
        connection.cancel()
    }

    private func receive() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 512 * 1024) { data, _, _, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? SocketError.closed)
                }
            }
        }
    }
}
