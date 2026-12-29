import AppKit
import SwiftUI
import Testing
@testable import DroidLink

/// Saves pictures of the windows for checking the design. Runs only when `DROIDLINK_PICTURES` names a folder.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["DROIDLINK_PICTURES"] != nil))
@MainActor
struct WindowPictureTests {
    private let folder = URL(filePath: ProcessInfo.processInfo.environment["DROIDLINK_PICTURES"] ?? "/tmp", directoryHint: .isDirectory)
    private let serial = ProcessInfo.processInfo.environment["DROIDLINK_TEST_DEVICE"] ?? "none"

    private func save(_ view: some View, name: String, size: CGSize, dark: Bool = true, wait: Duration = .seconds(1)) async throws {
        let window = NSWindow(contentRect: CGRect(origin: .init(x: 80, y: 80), size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: wait)
        let content = try #require(window.contentView)
        let picture = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: picture)
        try #require(picture.representation(using: .png, properties: [:])).write(to: folder.appending(path: name + ".png"))
        print("SNAP \(name) \(content.bounds.size)")
    }

    @Test(.timeLimit(.minutes(1))) func savesEveryWindow() async throws {
        let services = AppServices()
        await services.devices.refresh()
        func inApp(_ view: some View) -> some View {
            view.environment(services.settings).environment(services.devices).environment(services.notifications)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        var call = IncomingCall(serial: serial, notification: PhoneNotification(
            key: "k", package: "com.whatsapp", title: "Rahim Uddin", text: "Incoming voice call", isIncomingCall: true,
            answerLabel: "Answer", declineLabel: "Decline"))
        try await save(CallsView(calls: [call], respond: { _, _ in }, open: { _ in }, ignore: { _ in }), name: "call", size: CGSize(width: 320, height: 130))
        call.state = .failed(.answer)
        try await save(CallsView(calls: [call], respond: { _, _ in }, open: { _ in }, ignore: { _ in }), name: "call-failed", size: CGSize(width: 320, height: 130), dark: false)
        try await save(inApp(DashboardView(isConnecting: .constant(false))), name: "dashboard", size: CGSize(width: 720, height: 420))
        try await save(inApp(ConnectDeviceSheet()), name: "connect", size: CGSize(width: 560, height: 330))
        try await save(inApp(PairingCodeView(onConnect: {}, onPair: { _ in }).padding(24).frame(width: 560)), name: "pairing-code", size: CGSize(width: 560, height: 260))
        try await save(inApp(SettingsView()), name: "settings", size: CGSize(width: 720, height: 860))
        try await save(inApp(SettingsView()), name: "settings-light", size: CGSize(width: 720, height: 860), dark: false)
        try await save(inApp(PhoneFilesView(model: services.makeFiles(), serial: serial)), name: "files", size: CGSize(width: 440, height: 480), wait: .seconds(2))
        try await save(inApp(MirrorView(serial: serial, services: services)), name: "mirror", size: CGSize(width: 380, height: 780), wait: .seconds(4))
        try await save(inApp(MirrorView(serial: "missing", services: services)), name: "mirror-failed", size: CGSize(width: 380, height: 780), wait: .seconds(2))
    }
}
