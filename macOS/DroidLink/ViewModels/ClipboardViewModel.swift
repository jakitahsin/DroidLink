import AppKit
import Observation

/// Brings text copied on connected phones to the Mac, also when no phone is being mirrored.
@MainActor
@Observable
final class ClipboardViewModel {
    /// Phones with an open mirroring window, by window. Mirroring has its own clipboard connection,
    /// and only that one can tell a real copy from text that the Mac has just sent.
    private var mirrored: [UUID: String] = [:]

    @ObservationIgnored private let server: any ClipboardConnecting
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private let pasteboard: NSPasteboard

    init(server: any ClipboardConnecting, retryDelay: Duration = .seconds(5), pasteboard: NSPasteboard = .general) {
        self.server = server
        self.retryDelay = retryDelay
        self.pasteboard = pasteboard
    }

    func setMirrored(_ serial: String?, window: UUID) {
        if mirrored[window] != serial { mirrored[window] = serial }
    }

    /// The connected phones that need their own clipboard connection.
    func phonesToWatch(_ connected: [String]) -> [String] {
        connected.filter { !mirrored.values.contains($0) }
    }

    /// Copies until the surrounding task is cancelled.
    func watch(_ serials: [String], using adb: ADBInstallation) async {
        guard !serials.isEmpty else { return }
        // Without this, macOS slows the app down in the background and copies arrive late.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Sharing a phone's clipboard")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        await withTaskGroup(of: Void.self) { group in
            for serial in serials {
                group.addTask { await self.watch(serial, using: adb) }
            }
        }
    }

    private func watch(_ serial: String, using adb: ADBInstallation) async {
        while !Task.isCancelled {
            // A failure stays silent: the list of phones shows whether a phone is connected.
            try? await server.watchClipboard(serial: serial, using: adb) { [weak self] text in
                await self?.copy(text)
            }
            try? await Task.sleep(for: retryDelay)
        }
    }

    private func copy(_ text: String) {
        guard !Task.isCancelled, !text.isEmpty, pasteboard.string(forType: .string) != text else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
