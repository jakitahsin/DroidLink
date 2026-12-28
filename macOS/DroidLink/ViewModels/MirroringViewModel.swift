import AppKit
import AVFoundation
import Observation

/// State and actions of one mirroring window.
@MainActor
@Observable
final class MirroringViewModel {
    enum Phase: Equatable {
        case starting
        case streaming
        case reconnecting
        case failed(String)
    }

    private(set) var phase = Phase.starting
    private(set) var pictureSize = CGSize.zero
    private(set) var isSoundUnavailable = false
    private(set) var isPhoneScreenOff = false
    /// A short confirmation shown over the picture, such as "Screenshot saved".
    private(set) var notice: String?
    var isMuted = false { didSet { audio.isMuted = isMuted } }
    /// ADB's name for the phone. It can change when the phone reconnects.
    private(set) var serial: String

    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored private let audio = AudioPlayer()
    @ObservationIgnored private let server: any MirroringStarting
    @ObservationIgnored private let phones: any PhoneIdentifying
    @ObservationIgnored private let adb: @MainActor () -> ADBInstallation?
    @ObservationIgnored private let options: @MainActor () -> MirroringOptions
    @ObservationIgnored private let reconnects: @MainActor () -> Bool
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private let maximumRetries = 60
    @ObservationIgnored private var control: SocketStream?
    @ObservationIgnored private var sharesClipboard = true
    @ObservationIgnored private var hardwareID: String?
    /// Text sent to the phone's clipboard moments ago. The phone can report it back, and that
    /// echo must not replace what is on the Mac's clipboard.
    @ObservationIgnored private var recentlySent: [(text: String, time: ContinuousClock.Instant)] = []
    @ObservationIgnored private var hadPicture = false
    @ObservationIgnored private var noticeCount = 0

    init(
        serial: String,
        server: any MirroringStarting,
        phones: any PhoneIdentifying,
        adb: @escaping @MainActor () -> ADBInstallation?,
        options: @escaping @MainActor () -> MirroringOptions,
        reconnects: @escaping @MainActor () -> Bool,
        retryDelay: Duration = .seconds(2),
        pasteboard: NSPasteboard = .general
    ) {
        self.serial = serial
        self.server = server
        self.phones = phones
        self.adb = adb
        self.options = options
        self.reconnects = reconnects
        self.retryDelay = retryDelay
        self.pasteboard = pasteboard
        layer.videoGravity = .resizeAspect
    }

    /// Mirrors until the surrounding task is cancelled, which happens when the window closes.
    func run() async {
        phase = .starting
        hadPicture = false
        // Keeps macOS from slowing down the sound and picture while another app is in front.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Mirroring a phone")
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            audio.stop()
        }

        var retries = 0
        while !Task.isCancelled {
            do {
                try await mirrorOnce()
            } catch {
                control = nil
                if Task.isCancelled { return }
                if phase == .streaming { retries = 0 }
                guard hadPicture, reconnects(), retries < maximumRetries else {
                    phase = .failed(error.localizedDescription)
                    return
                }
                retries += 1
                phase = .reconnecting
                repeat { try? await Task.sleep(for: retryDelay) } while await isPhoneAway() && !Task.isCancelled
            }
        }
    }

    /// A phone can be away for as long as it likes. Only failures of a phone that is there count
    /// towards the limit.
    private func isPhoneAway() async -> Bool {
        guard hardwareID != nil, reconnects() else { return false }
        return await !findPhone()
    }

    /// Finds the phone again, because it has another serial after Wireless debugging was off.
    @discardableResult private func findPhone() async -> Bool {
        guard let adb = adb(), let hardwareID,
              let found = await phones.serial(ofPhone: hardwareID, preferring: serial, using: adb) else { return false }
        serial = found
        return true
    }

    private func mirrorOnce() async throws {
        guard let adb = adb() else { throw ADBLocatorError.notInstalled }
        await findPhone()
        let options = options()
        if hardwareID == nil { hardwareID = await phones.hardwareID(of: serial, using: adb) }
        let connection = try await server.start(serial: serial, options: options, using: adb)
        defer { connection.close() }
        try Task.checkCancellation()
        sharesClipboard = options.sharesClipboard
        control = connection.control
        isSoundUnavailable = false
        isPhoneScreenOff = false
        let session = MirroringSession(
            connection: connection, video: VideoRenderer(layer.sampleBufferRenderer), audio: audio)
        try await session.run { [weak self] event in await self?.handle(event, options: options) }
    }

    private func handle(_ event: MirroringSession.Event, options: MirroringOptions) {
        switch event {
        case .pictureSize(let width, let height):
            pictureSize = CGSize(width: width, height: height)
        case .firstFrame:
            hadPicture = true
            phase = .streaming
            if options.turnsScreenOff { setPhoneScreen(on: false) }
        case .clipboard(let text):
            recentlySent.removeAll { $0.time < .now - .seconds(2) }
            guard !recentlySent.contains(where: { $0.text == text }) else { return }
            guard !text.isEmpty, pasteboard.string(forType: .string) != text else { return }
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        case .soundUnavailable:
            isSoundUnavailable = true
        }
    }

    // MARK: Actions

    func send(_ message: ControlMessage) {
        guard phase == .streaming else { return }
        if case .setClipboard(let text, _) = message { recentlySent.append((text, .now)) }
        control?.send(message.data)
    }

    func press(_ key: PhoneKey, modifiers: KeyModifiers = []) {
        send(.key(.down, key, modifiers: modifiers))
        send(.key(.up, key, modifiers: modifiers))
    }

    func goBack() {
        send(.backOrWake(.down))
        send(.backOrWake(.up))
    }

    func type(_ text: String) {
        messages(forTyping: text).forEach(send)
    }

    /// Android can only type characters that exist on its built-in keyboard. Anything else,
    /// such as Bangla or emoji, is pasted instead.
    func messages(forTyping text: String) -> [ControlMessage] {
        guard !text.isEmpty else { return [] }
        guard text.allSatisfy(\.isASCII) else { return [.setClipboard(text, paste: true)] }
        var rest = Substring(text)
        var messages: [ControlMessage] = []
        while !rest.isEmpty {
            messages.append(.text(String(rest.prefix(ControlMessage.maximumTextLength))))
            rest = rest.dropFirst(ControlMessage.maximumTextLength)
        }
        return messages
    }

    /// Moves to the start, then selects to the end. Some Android keyboards, such as Ridmik, keep
    /// Ctrl+A for themselves. The direction matters: Android refuses to copy a selection whose
    /// cursor is at the very start of the text.
    func selectAll() {
        press(.moveHome, modifiers: .control)
        send(.key(.down, .shift, modifiers: .shift))
        press(.moveEnd, modifiers: [.shift, .control])
        send(.key(.up, .shift))
    }

    func copy(cut: Bool = false) {
        send(.getClipboard(cut ? .cut : .copy))
    }

    func paste() {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else { return }
        // scrcpy refuses messages above 256 KB and would end the session.
        guard text.utf8.count < 250_000 else {
            show("That text is too long to paste")
            return
        }
        send(.setClipboard(text, paste: true))
    }

    func setPhoneScreen(on isOn: Bool) {
        send(.setScreenPower(isOn))
        isPhoneScreenOff = !isOn
    }

    func takeScreenshot(using files: FilesViewModel) async {
        if await files.screenshot(of: serial) != nil { show("Screenshot saved in Downloads") }
    }

    func show(_ text: String) {
        noticeCount += 1
        let current = noticeCount
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if noticeCount == current { notice = nil }
        }
    }
}
