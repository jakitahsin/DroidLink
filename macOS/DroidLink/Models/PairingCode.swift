import Foundation

/// A one-time code that lets a phone pair by scanning a picture.
///
/// The phone reads a name and a password from it, then announces itself on Wi-Fi under that name.
struct PairingCode: Equatable, Sendable {
    let serviceName: String
    let password: String

    init() {
        // Letters and digits only, because other characters have a meaning inside the QR text.
        let characters = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"
        func random(_ count: Int) -> String { String((0..<count).map { _ in characters.randomElement()! }) }
        serviceName = "droidlink-" + random(8)
        password = random(12)
    }

    /// The format that Android's "Pair device with QR code" expects.
    var text: String { "WIFI:T:ADB;S:\(serviceName);P:\(password);;" }
}
