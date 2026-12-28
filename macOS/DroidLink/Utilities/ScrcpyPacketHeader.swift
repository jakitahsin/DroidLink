import Foundation

enum ScrcpyProtocolError: LocalizedError, Equatable {
    case unsupportedVideo
    case invalidData

    var errorDescription: String? {
        switch self {
        case .unsupportedVideo: "The phone could not start its video encoder."
        case .invalidData: "The phone sent data DroidLink does not understand."
        }
    }
}

/// The 12 bytes in front of every packet in scrcpy's video and sound streams.
enum ScrcpyPacketHeader: Equatable, Sendable {
    /// The picture size changed, for example because the phone was rotated. No data follows.
    case session(width: Int, height: Int)
    case config(size: Int)
    case media(size: Int, isKeyFrame: Bool)

    static let length = 12
    private static let largestPacket = 32 * 1024 * 1024

    init(_ data: Data) throws {
        guard data.count == Self.length else { throw ScrcpyProtocolError.invalidData }
        let flags = data.bigEndianInteger(at: 0, as: UInt64.self)
        let last = Int(data.bigEndianInteger(at: 8, as: UInt32.self))
        if flags & (1 << 63) != 0 {
            let width = Int(flags & 0xFFFF_FFFF)
            guard (1...16384).contains(width), (1...16384).contains(last) else { throw ScrcpyProtocolError.invalidData }
            self = .session(width: width, height: last)
            return
        }
        guard last <= Self.largestPacket else { throw ScrcpyProtocolError.invalidData }
        if flags & (1 << 62) != 0 {
            self = .config(size: last)
        } else {
            self = .media(size: last, isKeyFrame: flags & (1 << 61) != 0)
        }
    }
}

extension Data {
    /// Reads a number stored with its most significant byte first.
    func bigEndianInteger<T: FixedWidthInteger>(at offset: Int, as type: T.Type) -> T {
        dropFirst(offset).prefix(MemoryLayout<T>.size).reduce(0) { $0 << 8 | T($1) }
    }

    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
