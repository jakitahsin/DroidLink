import AVFoundation
import CoreMedia
import AppKit
import Foundation
import Synchronization
import Testing
@testable import DroidLink

private let adb = ADBInstallation(executable: URL(filePath: "/fake/adb"), version: "1")

struct ScrcpyPacketHeaderTests {
    @Test func readsEveryKind() throws {
        #expect(try ScrcpyPacketHeader(Data([0x80, 0, 0, 0, 0, 0, 2, 0x80, 0, 0, 5, 0])) == .session(width: 640, height: 1280))
        #expect(try ScrcpyPacketHeader(Data([0x40, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 30])) == .config(size: 30))
        #expect(try ScrcpyPacketHeader(Data([0x20, 0, 0, 0, 0, 0, 0, 9, 0, 1, 0, 0])) == .media(size: 65536, isKeyFrame: true))
        #expect(try ScrcpyPacketHeader(Data([0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 1])) == .media(size: 1, isKeyFrame: false))
    }

    @Test func rejectsImpossibleValues() {
        #expect(throws: ScrcpyProtocolError.self) { try ScrcpyPacketHeader(Data(count: 11)) }
        #expect(throws: ScrcpyProtocolError.self) {
            try ScrcpyPacketHeader(Data([0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF]))
        }
        #expect(throws: ScrcpyProtocolError.self) {
            try ScrcpyPacketHeader(Data([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        }
    }
}

struct H264SampleBuilderTests {
    // From a real H.264 video.
    private let sps: [UInt8] = [
        0x67, 0x64, 0x00, 0x0A, 0xAC, 0x72, 0x84, 0x44, 0x26, 0x84, 0x00, 0x00, 0x03,
        0x00, 0x04, 0x00, 0x00, 0x03, 0x00, 0xCA, 0x3C, 0x48, 0x96, 0x11, 0x80,
    ]
    private let pps: [UInt8] = [0x68, 0xE8, 0x43, 0x8F, 0x13, 0x21, 0x30]

    @Test func splitsUnitsAtBothStartCodes() {
        let data = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 1, 0x65, 0, 0, 3, 1])
        #expect(H264SampleBuilder.units(in: data) == [Data([0x67, 1, 2]), Data([0x68, 3]), Data([0x65, 0, 0, 3, 1])])
        #expect(H264SampleBuilder.units(in: Data([1, 2, 3])).isEmpty)
        #expect(H264SampleBuilder.units(in: Data()).isEmpty)
    }

    @Test func replacesStartCodesWithLengths() throws {
        var builder = H264SampleBuilder()
        try builder.configure(with: Data([0, 0, 0, 1] + sps + [0, 0, 0, 1] + pps))
        let sample = try builder.sample(from: Data([0, 0, 0, 1, 0x65, 9, 8]))
        #expect(try sample.dataBuffer?.dataBytes() == Data([0, 0, 0, 3, 0x65, 9, 8]))
        #expect(sample.sampleAttachments[0][.displayImmediately] as? Bool == true)
    }

    @Test func needsConfigurationFirst() {
        #expect(throws: ScrcpyProtocolError.self) { try H264SampleBuilder().sample(from: Data([0, 0, 1, 0x65])) }
        var builder = H264SampleBuilder()
        #expect(throws: ScrcpyProtocolError.self) { try builder.configure(with: Data([0, 0, 1, 0x65])) }
    }
}

/// The expected bytes follow `ControlMessageReader.java` in scrcpy 5.2.
struct ControlMessageTests {
    private let point = PhonePoint(x: 260, y: 1026, width: 1080, height: 1920)

    @Test func encodesKey() {
        #expect(ControlMessage.key(.up, .enter, repeatCount: 5, modifiers: .shift).data
            == Data([0, 1, 0, 0, 0, 66, 0, 0, 0, 5, 0, 0, 0, 1]))
    }

    @Test func encodesTouch() {
        #expect(ControlMessage.touch(.down, .first, point).data == Data(
            [2, 0] + [UInt8](repeating: 0xFF, count: 7) + [0xFE]
            + [0, 0, 1, 4, 0, 0, 4, 2, 4, 0x38, 7, 0x80, 0xFF, 0xFF] + [UInt8](repeating: 0, count: 8)))
    }

    @Test func encodesScrollAndLimitsIt() {
        let data = ControlMessage.scroll(point, horizontal: 1, vertical: -99).data
        #expect(data.count == 21)
        #expect(data[13..<17] == Data([0x08, 0, 0x80, 0]))
        #expect(ControlMessage.scroll(point, horizontal: 99, vertical: 0).data[13..<15] == Data([0x7F, 0xFF]))
    }

    @Test func encodesTextAndClipboard() {
        #expect(ControlMessage.text("hé").data == Data([1, 0, 0, 0, 3, 0x68, 0xC3, 0xA9]))
        #expect(ControlMessage.setClipboard("a", paste: true).data
            == Data([9, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0x61]))
        #expect(ControlMessage.getClipboard(.cut).data == Data([8, 2]))
        #expect(ControlMessage.setScreenPower(false).data == Data([10, 0]))
    }
}

@MainActor
struct PhoneInputTests {
    @Test func mapsPositionsToThePicture() {
        let picture = CGSize(width: 800, height: 1600), frame = CGRect(x: 100, y: 50, width: 400, height: 800)
        func point(_ x: CGFloat, _ y: CGFloat) -> PhonePoint {
            PhoneScreenNSView.phonePoint(for: CGPoint(x: x, y: y), picture: picture, frame: frame)
        }
        #expect(point(300, 450) == PhonePoint(x: 400, y: 800, width: 800, height: 1600))
        #expect(point(100, 850) == PhonePoint(x: 0, y: 0, width: 800, height: 1600))
        #expect(point(9999, -9999) == PhonePoint(x: 799, y: 1599, width: 800, height: 1600))
    }

    @Test func typesOrPastes() {
        let model = makeMirroring(server: FailingServer())
        #expect(model.messages(forTyping: "abc") == [.text("abc")])
        #expect(model.messages(forTyping: "আমি") == [.setClipboard("আমি", paste: true)])
        #expect(model.messages(forTyping: "") == [])
        #expect(model.messages(forTyping: String(repeating: "x", count: 700)).count == 3)
    }

    @Test func showsWhyMirroringFailed() async {
        let model = makeMirroring(server: FailingServer())
        await model.run()
        #expect(model.phase == .failed(ScrcpyServerError.missingFile.localizedDescription))
    }

    @Test func tryingAgainFindsThePhoneOnItsNewPort() async {
        let server = RecordingServer()
        let model = MirroringViewModel(
            serial: "old", server: server, phones: MovedPhone(), adb: { adb },
            options: { MirroringOptions() }, reconnects: { true }, retryDelay: .zero)
        await model.run()
        await model.run()
        #expect(server.serials.withLock { $0 } == ["old", "new"])
    }

    private func makeMirroring(server: any MirroringStarting) -> MirroringViewModel {
        MirroringViewModel(
            serial: "A", server: server, phones: NoPhones(), adb: { adb },
            options: { MirroringOptions() }, reconnects: { true }, retryDelay: .zero)
    }
}

@MainActor
struct ClipboardTests {
    @Test func copiesTextAndReconnects() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let phone = CopyingPhone()
        let model = ClipboardViewModel(server: phone, retryDelay: .zero, pasteboard: pasteboard)
        let task = Task { await model.watch(["A"], using: adb) }
        while phone.connections.withLock({ $0 }) < 3 { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        await task.value
        #expect(pasteboard.string(forType: .string) == "copied", "Empty text does not replace anything")
    }

    @Test func leavesMirroredPhonesToTheirWindow() {
        let model = ClipboardViewModel(server: CopyingPhone(), pasteboard: .withUniqueName())
        let first = UUID(), second = UUID()
        model.setMirrored("A", window: first)
        model.setMirrored("A", window: second)
        #expect(model.phonesToWatch(["A", "B"]) == ["B"])
        model.setMirrored(nil, window: first)
        #expect(model.phonesToWatch(["A", "B"]) == ["B"])
        model.setMirrored(nil, window: second)
        #expect(model.phonesToWatch(["A", "B"]) == ["A", "B"])
    }
}

private final class CopyingPhone: ClipboardConnecting {
    let connections = Mutex(0)
    func watchClipboard(serial: String, using adb: ADBInstallation, onCopy: @escaping @Sendable (String) async -> Void) async throws {
        connections.withLock { $0 += 1 }
        await onCopy("copied")
        await onCopy("")
        throw SocketError.closed
    }
}

private struct FailingServer: MirroringStarting {
    func start(serial: String, options: MirroringOptions, using adb: ADBInstallation) async throws -> ScrcpyConnection {
        throw ScrcpyServerError.missingFile
    }
}

private final class RecordingServer: MirroringStarting {
    let serials = Mutex<[String]>([])
    func start(serial: String, options: MirroringOptions, using adb: ADBInstallation) async throws -> ScrcpyConnection {
        serials.withLock { $0.append(serial) }
        throw ScrcpyServerError.missingFile
    }
}

private struct MovedPhone: PhoneIdentifying {
    func hardwareID(of serial: String, using adb: ADBInstallation) async -> String? { "phone" }
    func serial(ofPhone id: String, preferring serial: String, using adb: ADBInstallation) async -> String? { "new" }
}

private struct NoPhones: PhoneIdentifying {
    func hardwareID(of serial: String, using adb: ADBInstallation) async -> String? { nil }
    func serial(ofPhone id: String, preferring serial: String, using adb: ADBInstallation) async -> String? { nil }
}

struct ScrcpyServerTests {
    @Test func bundlesTheMatchingServer() throws {
        let file = try #require(ScrcpyServer(runner: ProcessRunner()).file)
        #expect(try Data(contentsOf: file).count == 734_678)
        #expect(Bundle.main.url(forResource: "scrcpy-LICENSE", withExtension: "txt") != nil)
    }

    @Test func buildsServerCommand() {
        let options = MirroringOptions(quality: .low, playsSound: false)
        let arguments = ScrcpyServer.arguments(serial: "S", id: "0000abcd", options: options.serverArguments)
        #expect(arguments.starts(with: ["-s", "S", "shell"]))
        #expect(arguments.contains("scid=0000abcd"))
        #expect(arguments.contains("audio=false"))
        #expect(arguments.contains("max_size=1024"))
    }

    @Test func findsTheReasonInTheLog() {
        #expect(ScrcpyServer.reason(in: "[server] INFO: x\n[server] ERROR: bad\nat y") == "[server] ERROR: bad")
    }
}

struct AudioPlayerTests {
    @Test func convertsSamples() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let buffer = try #require(AudioPlayer.buffer(from: Data([0, 0x40, 0, 0x80, 0, 0, 0xFF, 0x7F]), frames: 2, format: format))
        let channels = try #require(buffer.floatChannelData)
        #expect(channels[0][0] == 0.5)
        #expect(channels[1][0] == -1)
        #expect(channels[0][1] == 0)
        #expect(channels[1][1] > 0.99)
    }
}
