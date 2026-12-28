import Foundation

/// A validated `host:port` address, such as `192.168.1.20:37099`.
struct DeviceAddress: Equatable, Sendable, CustomStringConvertible {
    enum ValidationError: LocalizedError {
        case invalid

        var errorDescription: String? {
            "Enter the IP address and port shown on the phone, for example 192.168.1.20:37099."
        }
    }

    let host: String
    let port: UInt16

    init(_ text: String) throws {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        // The first character must be a letter or digit, so the text can never be read as an ADB option.
        guard parts.count == 2,
              parts[0].wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9.\-]*/) != nil,
              parts[1].allSatisfy(\.isNumber),
              let port = UInt16(parts[1]), port > 0 else { throw ValidationError.invalid }

        // Text made only of digits and dots has to be a complete IPv4 address.
        if parts[0].allSatisfy({ $0.isNumber || $0 == "." }) {
            let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
            guard octets.count == 4, octets.allSatisfy({ UInt8($0) != nil }) else {
                throw ValidationError.invalid
            }
        }
        host = String(parts[0])
        self.port = port
    }

    var description: String { "\(host):\(port)" }
}
