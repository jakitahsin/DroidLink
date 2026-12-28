import Foundation

struct PhoneNotification: Equatable, Hashable, Sendable {
    /// Android's own identifier. It stays the same when a notification is updated.
    let key: String
    let package: String
    let title: String
    let text: String

    /// ADB does not report app names, so this uses the last meaningful part of the package name.
    var appName: String {
        let generic: Set = ["android", "app", "apps", "mobile", "client", "com", "org", "net"]
        let parts = package.split(separator: ".").map(String.init)
        return (parts.last { !generic.contains($0.lowercased()) } ?? package).capitalized
    }
}
