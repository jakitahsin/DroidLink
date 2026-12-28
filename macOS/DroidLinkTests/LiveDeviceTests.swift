import AVFoundation
import Foundation
import Synchronization
import Testing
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

        #expect(model.layer.sampleBufferRenderer.status != .failed)
        #expect(try await shell("ps", "-Af", adb: adb).contains("com.genymobile.scrcpy.Server"))
        task.cancel()
        await task.value
        try await Task.sleep(for: .seconds(2))
        #expect(try await !shell("ps", "-Af", adb: adb).contains("com.genymobile.scrcpy"), "Nothing keeps running on the phone")
        #expect(try await shell("ls", "/data/local/tmp/", adb: adb).contains("droidlink-server") == false)
        let forwardsAfter = try await runner.run(adb.executable, arguments: ["forward", "--list"], timeout: .seconds(5)).standardOutput
        #expect(forwardsAfter == forwardsBefore)
    }

    @Test(.timeLimit(.minutes(1))) func copiesFilesBothWays() async throws {
        let adb = try await ADBLocator(runner: runner).locate(customPath: nil)
        let service = FileTransferService(runner: runner)
        let folder = FileManager.default.temporaryDirectory.appending(path: "DroidLinkLive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // A name that would be dangerous if any shell ever read it.
        let name = "DroidLink test $(reboot); 'ছবি' \(UUID().uuidString.prefix(6)).bin"
        let content = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let file = folder.appending(path: name)
        try content.write(to: file)

        let sent = try await service.send(file, serial: serial, using: adb)
        #expect(sent == "/sdcard/Download/" + name)
        #expect(try await service.files(in: .downloads, serial: serial, using: adb).contains(name))
        let back = try await service.receive(name, from: .downloads, to: folder, serial: serial, using: adb)
        #expect(back.lastPathComponent != name, "The original on the Mac is not replaced")
        #expect(try Data(contentsOf: back) == content)

        let screenshot = try await service.screenshot(to: folder, serial: serial, using: adb)
        #expect(try Data(contentsOf: screenshot).count > 1000)
    }
}
