import Foundation

struct PhoneNotification: Equatable, Hashable, Sendable {
    /// Android's own identifier. It stays the same when a notification is updated.
    let key: String
    let package: String
    let title: String
    let text: String
    /// True while a call is ringing, in any app.
    var isIncomingCall = false
    /// The words on a ringing call's buttons, when it has them.
    var answerLabel: String?
    var declineLabel: String?

    private static let knownNames = [
        "com.facebook.orca": "Messenger", "com.facebook.katana": "Facebook",
        "com.whatsapp": "WhatsApp", "com.whatsapp.w4b": "WhatsApp Business",
        "org.telegram.messenger": "Telegram",
        "com.google.android.dialer": "Phone", "com.android.dialer": "Phone",
        "com.samsung.android.incallui": "Phone", "com.android.server.telecom": "Phone",
    ]

    /// True for the phone's own calls, which Android itself can answer.
    var isPhoneApp: Bool { Self.knownNames[package] == "Phone" }

    var canAnswer: Bool { isPhoneApp || answerLabel != nil }
    var canDecline: Bool { isPhoneApp || declineLabel != nil }

    /// ADB does not report app names, so this uses the last meaningful part of the package name.
    var appName: String {
        if let name = Self.knownNames[package] { return name }
        let generic: Set = ["android", "app", "apps", "mobile", "client", "com", "org", "net"]
        let parts = package.split(separator: ".").map(String.init)
        return (parts.last { !generic.contains($0.lowercased()) } ?? package).capitalized
    }
}

/// A call that is ringing on a phone.
struct IncomingCall: Equatable, Identifiable, Sendable {
    let serial: String
    let notification: PhoneNotification
    var state = State.ringing

    enum State: Equatable, Sendable {
        case ringing, answering, declining
        case failed(CallAction)
    }

    var id: String { serial + notification.key }

    var caller: String {
        if !notification.title.isEmpty { return notification.title }
        return notification.text.isEmpty ? "Unknown caller" : notification.text
    }
}
