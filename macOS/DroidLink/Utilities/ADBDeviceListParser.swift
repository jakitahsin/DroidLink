import Foundation

/// Reads the text printed by `adb devices -l`.
///
///     List of devices attached
///     192.168.1.20:37099     device product:blueline model:Pixel_3 device:blueline transport_id:1
enum ADBDeviceListParser {
    enum ParserError: LocalizedError {
        case unexpectedOutput

        var errorDescription: String? { "ADB returned a device list that DroidLink could not read." }
    }

    static func parse(_ output: String) throws -> [AndroidDevice] {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        guard let header = lines.firstIndex(where: { $0.hasPrefix("List of devices") }) else {
            throw ParserError.unexpectedOutput
        }
        return lines[(header + 1)...].compactMap(parseLine)
    }

    private static func parseLine(_ line: String) -> AndroidDevice? {
        let line = line.trimmingCharacters(in: .whitespaces)
        // Lines starting with "*" are messages about ADB's background server.
        guard !line.isEmpty, !line.hasPrefix("*") else { return nil }

        // Known states are matched first because a wireless serial can contain a space,
        // for example "adb-1A2B (2)._adb-tls-connect._tcp".
        let knownState = /(?<serial>.+?)\s+(?<state>device|offline|unauthorized|authorizing|connecting|bootloader|recovery|sideload|rescue|host|no permissions)(?<details>\s.*)?/
        let anyState = /(?<serial>\S+)\s+(?<state>\S+)(?<details>\s.*)?/

        let serial, state, details: String
        if let match = line.wholeMatch(of: knownState) {
            (serial, state, details) = (String(match.serial), String(match.state), String(match.details ?? ""))
        } else if let match = line.wholeMatch(of: anyState) {
            (serial, state, details) = (String(match.serial), String(match.state), String(match.details ?? ""))
        } else {
            return nil
        }

        var device = AndroidDevice(serial: serial, state: .init(adbValue: state))
        for field in details.split(separator: " ") {
            let parts = field.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "model": device.model = parts[1]
            case "product": device.product = parts[1]
            case "device": device.codename = parts[1]
            case "transport_id": device.transportID = parts[1]
            default: break
            }
        }
        return device
    }
}
