import Foundation

/// One entry reported by `adb devices -l`.
struct AndroidDevice: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        case connected
        case offline
        case unauthorized
        case connecting
        /// Recovery, bootloader and any state this version does not know about.
        case other(String)

        init(adbValue: String) {
            switch adbValue {
            case "device": self = .connected
            case "offline": self = .offline
            case "unauthorized": self = .unauthorized
            case "authorizing", "connecting": self = .connecting
            default: self = .other(adbValue)
            }
        }
    }

    enum Transport: String, Sendable {
        case wireless = "Wi-Fi"
        case usb = "USB"
        case emulator = "Emulator"
    }

    let serial: String
    let state: State
    var model: String?
    var product: String?
    var codename: String?
    var transportID: String?

    var id: String { serial }

    var displayName: String {
        // ADB replaces spaces in model names with underscores.
        model?.replacingOccurrences(of: "_", with: " ") ?? "Android device"
    }

    var transport: Transport {
        if serial.hasPrefix("emulator-") { return .emulator }
        // Paired devices found over mDNS use a service name instead of an address.
        if serial.contains("._adb") || address != nil { return .wireless }
        return .usb
    }

    /// Present only when ADB identifies the device by `host:port`.
    var address: DeviceAddress? { try? DeviceAddress(serial) }
}
