import Foundation

/// An ADB executable that has been run successfully at least once.
struct ADBInstallation: Equatable, Sendable {
    let executable: URL
    let version: String
}
