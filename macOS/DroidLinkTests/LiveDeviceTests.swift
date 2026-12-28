import AppKit
import AVFoundation
import CoreImage
import Foundation
import Synchronization
import Testing
import VideoToolbox
@testable import DroidLink

/// Tests with a real phone or emulator. They run only when `DROIDLINK_TEST_DEVICE` holds its serial.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["DROIDLINK_TEST_DEVICE"] != nil))
struct LiveDeviceTests {
    private let serial = ProcessInfo.processInfo.environment["DROIDLINK_TEST_DEVICE"] ?? ""
    private let runner = ProcessRunner()

    private func shell(_ arguments: String..., adb: ADBInstallation) async throws -> String {
        try await runner.run(adb.executable, arguments: ["-s", serial, "shell"] + arguments, timeout: .seconds(20)).standardOutput
    }

    @Test(.timeLimit(.minutes(1))) @MainActor func mirrorsRotatesAndCleansUp() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let forwardsBefore = try await runner.run(adb.executable, arguments: ["forward", "--list"], timeout: .seconds(5)).standardOutput
        let model = MirroringViewModel(
            serial: serial, server: ScrcpyServer(runner: runner), phones: PhoneIdentityService(runner: runner),
            adb: { adb }, options: { MirroringOptions(quality: .low) }, reconnects: { false })
        let start = ContinuousClock.now
        let task = Task { await model.run() }
        while model.phase == .starting { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.phase == .streaming)
        print("First picture after \(ContinuousClock.now - start), size \(model.pictureSize), sound unavailable: \(model.isSoundUnavailable)")
        #expect(max(model.pictureSize.width, model.pictureSize.height) <= 1024)

        // Home screens often stay upright, so use an app that rotates.
        _ = try await shell("am", "start", "-a", "android.settings.SETTINGS", adb: adb)
        try await Task.sleep(for: .seconds(2))
        let before = model.pictureSize
        model.send(.rotate)
        for _ in 0..<100 where model.pictureSize == before { try await Task.sleep(for: .milliseconds(50)) }
        #expect((model.pictureSize.width > model.pictureSize.height) != (before.width > before.height), "The picture follows a rotation")
        model.send(.rotate)
        try await Task.sleep(for: .seconds(1))
        model.press(.home)

        #expect(model.layer.sampleBufferRenderer.status == .rendering)
        #expect(try await shell("ps", "-Af", adb: adb).contains("com.genymobile.scrcpy.Server"))
        task.cancel()
        await task.value
        try await Task.sleep(for: .seconds(2))
        #expect(try await !shell("ps", "-Af", adb: adb).contains("com.genymobile.scrcpy"), "Nothing keeps running on the phone")
        #expect(try await shell("ls", "/data/local/tmp/", adb: adb).contains("droidlink-server") == false)
        let forwardsAfter = try await runner.run(adb.executable, arguments: ["forward", "--list"], timeout: .seconds(5)).standardOutput
        #expect(forwardsAfter == forwardsBefore)
    }

    /// Decodes the first frame the way the window does. `DROIDLINK_PICTURES` can name a folder to save it in.
    @Test(.timeLimit(.minutes(1))) func decodesThePicture() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let connection = try await ScrcpyServer(runner: runner)
            .start(serial: serial, options: MirroringOptions(playsSound: false), using: adb)
        defer { connection.close() }
        let video = connection.video
        _ = try await video.read(64 + 4)
        var builder = H264SampleBuilder()
        var size = CGSize.zero
        var sample: CMSampleBuffer?
        while sample == nil {
            switch try ScrcpyPacketHeader(await video.read(ScrcpyPacketHeader.length)) {
            case .session(let width, let height): size = CGSize(width: width, height: height)
            case .config(let count): try builder.configure(with: await video.read(count))
            case .media(let count, let isKeyFrame):
                #expect(isKeyFrame)
                sample = try builder.sample(from: await video.read(count))
            }
        }
        let format = try #require(sample?.formatDescription)
        var session: VTDecompressionSession?
        #expect(VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil,
            imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &session) == noErr)
        let decoded = Mutex<CIImage?>(nil)
        let status = VTDecompressionSessionDecodeFrame(try #require(session), sampleBuffer: try #require(sample), flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
            if status == noErr, let image { decoded.withLock { $0 = CIImage(cvPixelBuffer: image) } }
        }
        #expect(status == noErr)
        let image = try #require(decoded.withLock { $0 })
        #expect(image.extent.size == size)
        if let folder = ProcessInfo.processInfo.environment["DROIDLINK_PICTURES"] {
            try CIContext().writePNGRepresentation(
                of: image, to: URL(filePath: folder).appending(path: "video.png"), format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
    }

    @Test(.timeLimit(.minutes(1))) func copiesFilesBothWays() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let service = FileTransferService(runner: runner)
        let folder = FileManager.default.temporaryDirectory.appending(path: "DroidLinkLive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID().uuidString
        // A name that would be dangerous if any shell ever read it.
        let name = "DroidLink test $(reboot); 'ছবি' \(id).bin"
        let content = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let file = folder.appending(path: name)
        try content.write(to: file)

        let sent = try await service.send(file, serial: serial, using: adb)
        #expect(sent == "/sdcard/Download/" + name)
        #expect(try await service.files(in: .downloads, serial: serial, using: adb).contains(name))
        let back = try await service.receive(name, from: .downloads, to: folder, serial: serial, using: adb)
        #expect(back.lastPathComponent != name, "The original on the Mac is not replaced")
        #expect(try Data(contentsOf: back) == content)

        // The unique number makes sure that only this test's file is removed.
        _ = try await shell("rm", "-f", "/sdcard/Download/*\(id).bin", adb: adb)
        #expect(try await !service.files(in: .downloads, serial: serial, using: adb).contains(name))

        let screenshot = try await service.screenshot(to: folder, serial: serial, using: adb)
        #expect(try Data(contentsOf: screenshot).count > 1000)
    }

    /// Sends real Mac events to the phone view and asks the phone what it received.
    @Test(.timeLimit(.minutes(1))) @MainActor func mouseKeyboardAndClipboardReachThePhone() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = MirroringViewModel(
            serial: serial, server: ScrcpyServer(runner: runner), phones: PhoneIdentityService(runner: runner),
            adb: { adb }, options: { MirroringOptions(playsSound: false) }, reconnects: { false }, pasteboard: pasteboard)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 800), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = PhoneScreenNSView(model: model)
        window.contentView = view
        defer { window.close() }
        let task = Task { await model.run() }
        while model.phase == .starting { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.phase == .streaming)
        view.pictureSize = model.pictureSize
        #expect(abs(view.bounds.width / view.bounds.height - model.pictureSize.width / model.pictureSize.height) < 0.01, "The window takes the phone's shape")

        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func shift(_ isDown: Bool) {
            view.flagsChanged(with: NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: isDown ? .shift : [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!)
        }
        func press(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = []) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
                type == .keyDown ? view.keyDown(with: event) : view.keyUp(with: event)
            }
        }
        func screen() async throws -> String {
            // Android sometimes stops this tool before it has written anything.
            for _ in 0..<4 {
                _ = try await shell("rm", "-f", "/data/local/tmp/droidlink-ui.xml", adb: adb)
                _ = try await shell("uiautomator", "dump", "/data/local/tmp/droidlink-ui.xml", adb: adb)
                let text = try await shell("cat", "/data/local/tmp/droidlink-ui.xml", adb: adb)
                if text.contains("</hierarchy>") { return text }
            }
            return ""
        }
        /// The search box. Its type depends on the phone's maker.
        func field(in screen: String) -> Substring? {
            screen.split(separator: "<node").first { $0.contains("android.widget.EditText") || $0.contains("search_src_text") }
        }
        /// The Mac position of the middle of the search box.
        func fieldPosition(in screen: String) throws -> CGPoint {
            let node = try #require(field(in: screen), "The search box is on the phone's screen")
            let box = try #require(node.firstMatch(of: /bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/))
            let x = (Double(box.1)! + Double(box.3)!) / 2, y = (Double(box.2)! + Double(box.4)!) / 2
            return CGPoint(x: x / phoneSize.width * view.bounds.width, y: view.bounds.height * (1 - y / phoneSize.height))
        }

        func fieldText() async throws -> String? {
            try await field(in: screen())?.firstMatch(of: /text="([^"]*)"/).map { String($0.1) }
        }
        let reported = try #require(try await shell("wm", "size", adb: adb).firstMatch(of: /(\d+)x(\d+)/))
        let phoneSize = CGSize(width: Double(reported.1)!, height: Double(reported.2)!)

        _ = try await shell("am", "start", "-S", "-W", "-a", "android.settings.SETTINGS", adb: adb)
        try await Task.sleep(for: .seconds(1))
        let top = try await screen()

        // Drag upwards to scroll the list.
        let middle = CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.35)
        view.mouseDown(with: mouse(.leftMouseDown, middle))
        for step in 1...15 {
            view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: middle.x, y: middle.y + CGFloat(step) * 12)))
            try await Task.sleep(for: .milliseconds(16))
        }
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: middle.x, y: middle.y + 180)))
        try await Task.sleep(for: .seconds(1))
        #expect(try await screen() != top, "Dragging scrolls the phone")

        // The search box in Settings is a safe place to type.
        _ = try await shell("am", "start", "-S", "-W", "-a", "android.settings.APP_SEARCH_SETTINGS", adb: adb)
        try await Task.sleep(for: .seconds(2))
        let form = try await screen()
        let position = try fieldPosition(in: form)
        view.mouseDown(with: mouse(.leftMouseDown, position))
        view.mouseUp(with: mouse(.leftMouseUp, position))
        try await Task.sleep(for: .seconds(1))
        shift(true); press("H", code: 4, modifiers: .shift); shift(false)
        press("i", code: 34); press("x", code: 7); press("\u{7F}", code: 51); press("7", code: 26)
        view.insertText(" আমি", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .seconds(1))
        #expect(try await fieldText() == "Hi7 আমি", "Typing, delete and Bangla arrive")
        #expect(pasteboard.string(forType: .string) == nil, "Typing does not touch the Mac's clipboard")

        view.selectAll(nil)
        try await Task.sleep(for: .milliseconds(300))
        view.copy(nil as Any?)
        for _ in 0..<40 where pasteboard.string(forType: .string) == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(pasteboard.string(forType: .string) == "Hi7 আমি", "Copying on the phone fills the Mac's clipboard")

        pasteboard.clearContents()
        pasteboard.setString("From Mac", forType: .string)
        view.paste(nil)
        try await Task.sleep(for: .seconds(1))
        #expect(try await fieldText() == "From Mac", "Pasting replaces the selection")

        pasteboard.clearContents()
        view.selectAll(nil)
        try await Task.sleep(for: .milliseconds(300))
        view.cut(nil as Any?)
        for _ in 0..<40 where pasteboard.string(forType: .string) == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(pasteboard.string(forType: .string) == "From Mac", "Cutting on the phone fills the Mac's clipboard")
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await fieldText()?.contains("From Mac") == false, "Cutting removes the text")

        model.press(.home)
        _ = try await shell("rm", "-f", "/data/local/tmp/droidlink-ui.xml", adb: adb)
        task.cancel()
        await task.value
    }

    /// Replaces the phone's clipboard, but touches nothing on its screen.
    @Test(.timeLimit(.minutes(1))) @MainActor func copiesWithoutMirroring() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let server = ScrcpyServer(runner: runner)
        let model = ClipboardViewModel(server: server, retryDelay: .milliseconds(200), pasteboard: pasteboard)
        let before = try await shell("dumpsys", "power", "|", "grep", "mWakefulness=", adb: adb)
        let task = Task { await model.watch([serial], using: adb) }
        try await Task.sleep(for: .seconds(4))
        #expect(try await shell("dumpsys", "power", "|", "grep", "mWakefulness=", adb: adb) == before, "The screen stays as it is")
        // A second connection stands in for an app on the phone that copies something.
        let other = try await server.start(serial: serial, options: MirroringOptions(quality: .low, playsSound: false, sharesClipboard: false), using: adb)
        let text = "আমি copied \(UUID().uuidString)"
        let start = ContinuousClock.now
        other.control.send(ControlMessage.setClipboard(text, paste: false).data)
        while pasteboard.string(forType: .string) != text, ContinuousClock.now - start < .seconds(5) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(pasteboard.string(forType: .string) == text)
        print("Sound: clipboard arrived after \(ContinuousClock.now - start)")
        other.close()
        // The app that hosts these tests can have a clipboard connection of its own.
        func servers() async throws -> Int {
            try await shell("ps", "-Af", adb: adb).split(separator: "\n").count { $0.contains("app_process") && $0.contains("video=false") }
        }
        let during = try await servers()
        task.cancel()
        await task.value
        let end = ContinuousClock.now
        while try await servers() >= during, ContinuousClock.now - end < .seconds(8) { try await Task.sleep(for: .milliseconds(200)) }
        #expect(try await servers() < during, "This connection's server ends on the phone")
    }

    @Test(.timeLimit(.minutes(1))) func hearsThePhone() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let connection = try await ScrcpyServer(runner: runner).start(serial: serial, options: MirroringOptions(quality: .low), using: adb)
        defer { connection.close() }
        let video = connection.video
        let drain = Task { while true { _ = try await video.read(1) } }
        defer { drain.cancel() }
        let audio = try #require(connection.audio)
        #expect(try await audio.read(4) == Data([0, 0x72, 0x61, 0x77]))
        // Android's own music player opens one of the built-in ringtones. Phones without that player
        // need a sound that is already playing, announced with `DROIDLINK_SOUND_IS_PLAYING`.
        if ProcessInfo.processInfo.environment["DROIDLINK_SOUND_IS_PLAYING"] == nil {
            _ = try await shell("am", "start", "-a", "android.intent.action.VIEW", "-t", "audio/ogg",
                                "-d", "file:///product/media/audio/ringtones/Sceptrum.ogg", adb: adb)
        }
        var loudest = 0, packets = 0
        let end = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < end, loudest < 200 {
            guard case .media(let size, _) = try ScrcpyPacketHeader(await audio.read(ScrcpyPacketHeader.length)) else { continue }
            let data = try await audio.read(size)
            packets += 1
            data.withUnsafeBytes { for value in $0.bindMemory(to: Int16.self) { loudest = max(loudest, abs(Int(value))) } }
        }
        _ = try await shell("input", "keyevent", "BACK", adb: adb)
        print("Sound: \(packets) packets, loudest \(loudest)")
        #expect(loudest >= 200, "The ringtone is heard")
    }

    @Test(.timeLimit(.minutes(1))) @MainActor func recoversWhenTheServerStops() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let model = MirroringViewModel(
            serial: serial, server: ScrcpyServer(runner: runner),
            phones: LongAwayPhone(phones: PhoneIdentityService(runner: runner)),
            adb: { adb }, options: { MirroringOptions(quality: .low) }, reconnects: { true }, retryDelay: .milliseconds(10))
        let task = Task { await model.run() }
        while model.phase == .starting { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.phase == .streaming)
        _ = try await shell("pkill", "-f", "com.genymobile.scrcpy.Server", adb: adb)
        let start = ContinuousClock.now
        while model.phase == .streaming, ContinuousClock.now - start < .seconds(10) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.phase == .reconnecting)
        while model.phase == .reconnecting, ContinuousClock.now - start < .seconds(20) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.phase == .streaming)
        print("Sound: recovered after \(ContinuousClock.now - start)")
        task.cancel()
        await task.value
    }

    @Test(.timeLimit(.minutes(1))) func readsNotifications() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let text = "Ki khobor (\(UUID().uuidString.prefix(6)))?"
        // The phone's shell needs quotes around text with spaces. The test text is fixed, so this is safe.
        _ = try await shell("cmd notification post -t 'Rahim (work)' droidlink-test '\(text)'", adb: adb)
        try await Task.sleep(for: .milliseconds(500))
        let found = try await PhoneNotificationService(runner: runner).notifications(of: serial, using: adb)
        #expect(found.contains { $0.title == "Rahim (work)" && $0.text == text })
    }

    @Test(.timeLimit(.minutes(1))) func noticesANotificationAtOnce() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let service = PhoneNotificationService(runner: runner)
        // Let earlier changes pass, so that only the new one can end the wait.
        try await Task.sleep(for: .seconds(3))
        let post = Task {
            try await Task.sleep(for: .seconds(1))
            _ = try await shell("cmd notification post -t 'DroidLink' droidlink-wait 'Test'", adb: adb)
            return ContinuousClock.now
        }
        try await service.waitForChange(on: serial, using: adb)
        let noticed = ContinuousClock.now
        let delay = try await post.value - noticed
        print("Sound: noticed \(.zero - delay) after the phone confirmed it")
        #expect(abs(delay / .seconds(1)) < 1, "The wait ends because of this notification")
        let found = try await service.notifications(of: serial, using: adb)
        #expect(found.contains { $0.title == "DroidLink" })
    }

    /// A long run with constant movement. `DROIDLINK_ENDURANCE` sets its length in seconds.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DROIDLINK_ENDURANCE"] != nil)) @MainActor
    func keepsRunningWithoutGrowing() async throws {
        let seconds = Int(ProcessInfo.processInfo.environment["DROIDLINK_ENDURANCE"] ?? "") ?? 600
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let model = MirroringViewModel(
            serial: serial, server: ScrcpyServer(runner: runner), phones: PhoneIdentityService(runner: runner),
            adb: { adb }, options: { MirroringOptions() }, reconnects: { false })
        model.isMuted = true
        let task = Task { await model.run() }
        while model.phase == .starting { try await Task.sleep(for: .milliseconds(20)) }
        _ = try await shell("am", "start", "-S", "-W", "-a", "android.settings.SETTINGS", adb: adb)
        let start = ContinuousClock.now
        var memory: [Int] = []
        while ContinuousClock.now - start < .seconds(seconds), model.phase == .streaming {
            let point = PhonePoint(
                x: Int32(model.pictureSize.width / 2), y: Int32(model.pictureSize.height / 2),
                width: UInt16(model.pictureSize.width), height: UInt16(model.pictureSize.height))
            let direction = memory.count.isMultiple(of: 2) ? -1.0 : 1
            for _ in 0..<50 {
                model.send(.scroll(point, horizontal: 0, vertical: direction * 0.2))
                try await Task.sleep(for: .milliseconds(100))
            }
            memory.append(Self.memoryInMegabytes())
        }
        #expect(model.phase == .streaming, "Still running after \(ContinuousClock.now - start)")
        // The first minute includes one-time growth, such as loading the decoder.
        let early = memory.dropFirst(min(12, memory.count / 4)).first ?? 0, late = memory.last ?? 0
        print("Sound: endurance \(ContinuousClock.now - start), memory \(early) MB then \(late) MB, highest \(memory.max() ?? 0) MB")
        #expect(late - early < 60)
        task.cancel()
        await task.value
    }

    private static func memoryInMegabytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) / 1_048_576 : 0
    }
}

/// Seems to be away for more checks than there are retries.
private final class LongAwayPhone: PhoneIdentifying {
    let phones: PhoneIdentityService
    private let checks = Mutex(0)
    init(phones: PhoneIdentityService) { self.phones = phones }

    func hardwareID(of serial: String, using adb: ADBInstallation) async -> String? {
        await phones.hardwareID(of: serial, using: adb)
    }
    func serial(ofPhone id: String, preferring serial: String, using adb: ADBInstallation) async -> String? {
        guard checks.withLock({ $0 += 1; return $0 }) > 100 else { return nil }
        return await phones.serial(ofPhone: id, preferring: serial, using: adb)
    }
}
