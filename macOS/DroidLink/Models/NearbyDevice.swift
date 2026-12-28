import Foundation

/// A phone that announces Wireless debugging on the local network but is not connected yet.
struct NearbyDevice: Identifiable, Equatable, Sendable {
    /// The name the phone announces, for example `adb-89UX0ABCD-x1Y2z3`.
    let serviceName: String
    let address: DeviceAddress

    var id: String { serviceName }

    /// The phone's serial number, taken from the middle of the announced name.
    var serialNumber: String {
        let parts = serviceName.split(separator: "-")
        return parts.count >= 3 && parts[0] == "adb" ? String(parts[1]) : serviceName
    }

    /// ADB lists a connected phone either by address or by its announced name.
    func isSamePhone(as device: AndroidDevice) -> Bool {
        device.address == address || device.serial.hasPrefix(serviceName + ".")
    }
}
