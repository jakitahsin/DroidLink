import Foundation
import Testing
@testable import DroidLink

private let adb = ADBInstallation(executable: URL(filePath: "/fake/adb"), version: "1")

private struct ScriptedRunner: ProcessRunning {
    let handler: @Sendable ([String]) throws -> ProcessOutput
    func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessOutput { try handler(arguments) }
}

private func output(_ text: String, error: String = "", code: Int32 = 0) -> ProcessOutput {
    ProcessOutput(exitCode: code, standardOutput: text, standardError: error)
}

struct NotificationParserTests {
    private func record(_ name: String, importance: Int = 3, flags: String = "0x0", category: String = "", fullScreen: String = "null", actions: [String] = [], extras: String) -> String {
        """
            NotificationRecord(0x05: pkg=com.example.\(name) user=UserHandle{0} id=1 tag=t importance=\(importance) key=0|\(name): Notification(channel=x color=0x0 \(category)vis=PRIVATE))
              uid=2000 userId=0
              flags=\(flags)
              key=0|\(name)
              notification=
                    fullscreenIntent=\(fullScreen)
                    actions={
        \(actions.enumerated().map { "                        [\($0)] \"\($1)\" -> PendingIntent{1: x}" }.joined(separator: "\n"))
                      }
                    extras={
        \(extras)
                    }
              stats=SingleNotificationStats{}
              key=wrong

        """
    }

    @Test func readsTitleAndText() {
        let text = record("chat", extras: """
                        android.title=String (Rahim (work))
                        android.text=SpannableString (Hello, ki khobor?
            second line)
                        android.bigText=null
            """)
        #expect(NotificationParser.parse(text) == [PhoneNotification(
            key: "0|chat", package: "com.example.chat", title: "Rahim (work)", text: "Hello, ki khobor?\nsecond line")])
    }

    @Test func skipsNoise() {
        let extras = "                android.title=String (A)"
        #expect(NotificationParser.parse(record("silent", importance: 2, extras: extras)).isEmpty)
        #expect(NotificationParser.parse(record("music", flags: "0x62", extras: extras)).isEmpty)
        #expect(NotificationParser.parse(record("group", flags: "0x200", extras: extras)).isEmpty)
        #expect(NotificationParser.parse(record("empty", extras: "")).isEmpty)
        #expect(NotificationParser.parse("").isEmpty)
    }

    @Test func findsRingingCalls() {
        let extras = "                android.title=String (Rahim)"
        func isCall(flags: String, fullScreen: String = "null", type: Int? = nil, actions: [String] = []) -> Bool? {
            NotificationParser.parse(record(
                "chat", flags: flags, category: "category=call actions=2 ", fullScreen: fullScreen, actions: actions,
                extras: extras + (type.map { "\n                android.callType=Integer (\($0))" } ?? ""))).first?.isIncomingCall
        }
        #expect(isCall(flags: "0xc6") == true, "Messenger")
        #expect(isCall(flags: "0x2c2") == true, "WhatsApp, which also marks it as a group")
        #expect(isCall(flags: "0x2", fullScreen: "PendingIntent{1: x}") == true)
        #expect(isCall(flags: "0x2", type: 1) == true)
        #expect(isCall(flags: "0x46", actions: ["Decline", "Answer"]) == true, "Messenger, half a second later")
        #expect(isCall(flags: "0x46", actions: ["End call"]) == nil, "The call was answered")
        #expect(isCall(flags: "0x82", type: 2) == nil, "The call was answered")
    }

    @Test func readsCallButtons() {
        let call = NotificationParser.parse(record(
            "chat", flags: "0xc6", category: "category=call actions=2 ", actions: ["Decline", "Answer"],
            extras: "                android.title=String (Rahim)")).first
        #expect(call?.answerLabel == "Answer")
        #expect(call?.declineLabel == "Decline")
    }

    @Test func namesApps() {
        func name(_ package: String) -> String { PhoneNotification(key: "", package: package, title: "", text: "").appName }
        #expect(name("com.whatsapp") == "WhatsApp")
        #expect(name("com.facebook.orca") == "Messenger")
        #expect(name("com.instagram.android") == "Instagram")
    }
}

struct PhoneCallServiceTests {
    private actor Log {
        var commands: [[String]] = []
        func add(_ command: [String]) { commands.append(command) }
    }

    private struct LoggingRunner: ProcessRunning {
        let log = Log()
        var code: Int32 = 0
        func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessOutput {
            await log.add(arguments)
            return output("", code: arguments.contains("shell") ? code : 0)
        }
    }

    private func call(_ package: String, title: String = "Rahim") -> PhoneNotification {
        PhoneNotification(key: "k", package: package, title: title, text: "", isIncomingCall: true, answerLabel: "Answer", declineLabel: "Decline")
    }

    @Test func usesAndroidsKeysForPhoneCalls() async throws {
        let runner = LoggingRunner()
        let service = PhoneCallService(runner: runner, file: nil)
        try await service.respond(.answer, to: call("com.google.android.dialer"), on: "A", using: adb)
        try await service.respond(.decline, to: call("com.google.android.dialer"), on: "A", using: adb)
        let commands = await runner.log.commands
        try #require(commands.count == 2)
        #expect(commands[0].last!.hasSuffix("input keyevent KEYCODE_CALL"))
        #expect(commands[1].last!.hasSuffix("input keyevent KEYCODE_ENDCALL"))
        #expect(commands.allSatisfy { $0.last!.contains("grep -q mCallState=1 &&") }, "Only while a call is ringing")
    }

    @Test func neverPassesNamesToTheShell() throws {
        let name = "'; reboot; $(id) `id`"
        let arguments = try #require(PhoneCallService.buttonArguments(.decline, for: call("com.whatsapp", title: name)))
        #expect(arguments[0...1] == ["com.whatsapp", "decline"])
        #expect(arguments.dropFirst(2).allSatisfy { $0.wholeMatch(of: /'[A-Za-z0-9+\/=]*'/) != nil })
        #expect(arguments.last == "'\(Data(name.utf8).base64EncodedString())'")
        #expect(PhoneCallService.buttonArguments(.answer, for: call("com.x;reboot")) == nil)
    }

    @Test func reportsAMissingButton() async {
        let service = PhoneCallService(runner: LoggingRunner(code: 1), file: URL(filePath: "/fake/call-button"))
        await #expect(throws: PhoneCallError.self) {
            try await service.respond(.answer, to: call("com.whatsapp"), on: "A", using: adb)
        }
    }
}

@MainActor
struct NotificationsViewModelTests {
    private final class Center: NotificationShowing {
        var shown: [String] = []
        func requestPermission() async -> Bool { true }
        func show(_ notification: PhoneNotification, from serial: String) { shown.append(notification.text) }
    }

    private final class Panel: CallShowing {
        var calls: [IncomingCall] = []
        func show(_ calls: [IncomingCall]) { self.calls = calls }
    }

    @MainActor private final class Reader: PhoneNotificationReading {
        var texts = ["old"]
        func notifications(of serial: String, using adb: ADBInstallation) async throws -> [PhoneNotification] {
            texts.map { PhoneNotification(key: "k", package: "p", title: "t", text: $0, isIncomingCall: $0 == "call") }
        }
        func waitForChange(on serial: String, using adb: ADBInstallation) async throws {}
    }

    private struct Responder: CallResponding {
        var works = true
        func respond(_ action: CallAction, to call: PhoneNotification, on serial: String, using adb: ADBInstallation) async throws {
            if !works { throw PhoneCallError.noButton }
        }
    }

    @Test(arguments: [true, false]) func saysWhenThePhoneDidNotAnswer(works: Bool) async {
        let reader = Reader(), panel = Panel()
        let model = NotificationsViewModel(reader: reader, center: Center(), calls: panel, responder: Responder(works: works))
        reader.texts = ["call"]
        await model.check("A", using: adb)
        await model.respond(.answer, to: panel.calls[0], patience: .zero)
        #expect(panel.calls.first?.state == .failed(.answer), "It is still ringing")
        reader.texts = []
        await model.check("A", using: adb)
        reader.texts = ["call"]
        await model.check("A", using: adb)
        #expect(panel.calls.first?.state == .ringing, "The next call starts fresh")
    }

    @Test func removesAnAnsweredCall() async throws {
        let reader = Reader(), panel = Panel()
        let model = NotificationsViewModel(reader: reader, center: Center(), calls: panel, responder: Responder())
        reader.texts = ["call"]
        await model.check("A", using: adb)
        let answer = Task { await model.respond(.answer, to: panel.calls[0], patience: .milliseconds(200)) }
        while panel.calls.first?.state != .answering { await Task.yield() }
        reader.texts = []
        await model.check("A", using: adb)
        await answer.value
        #expect(panel.calls.isEmpty)
    }

    @Test func showsACallUntilItStopsRinging() async {
        let center = Center(), reader = Reader(), panel = Panel()
        let model = NotificationsViewModel(reader: reader, center: center, calls: panel, responder: Responder())
        reader.texts = ["call"]
        await model.check("A", using: adb)
        #expect(panel.calls.map(\.caller) == ["t"], "Also at the first look")
        model.ignore(panel.calls[0])
        await model.check("A", using: adb)
        #expect(panel.calls.isEmpty, "Ignored while it rings")
        reader.texts = []
        await model.check("A", using: adb)
        reader.texts = ["call"]
        await model.check("A", using: adb)
        #expect(panel.calls.count == 1, "A new call shows again")
        reader.texts = []
        await model.check("A", using: adb)
        #expect(panel.calls.isEmpty)
        #expect(center.shown.isEmpty, "A call is not also a notification")
    }

    @Test func showsOnlyNewNotificationsOnce() async {
        let center = Center(), reader = Reader()
        let model = NotificationsViewModel(reader: reader, center: center, calls: Panel(), responder: Responder())
        await model.start()
        await model.check("A", using: adb)
        #expect(center.shown.isEmpty)
        reader.texts = ["old", "new"]
        await model.check("A", using: adb)
        await model.check("A", using: adb)
        #expect(center.shown == ["new"])
    }
}

struct FileTransferTests {
    @Test func listsFilesWithoutFolders() async throws {
        let service = FileTransferService(runner: ScriptedRunner { arguments in
            #expect(arguments == ["-s", "S", "shell", "ls", "-1pt", "/sdcard/DCIM/Camera/"])
            return output("my photo.jpg\nold/\nb.mp4\n")
        })
        #expect(try await service.files(in: .camera, serial: "S", using: adb) == ["my photo.jpg", "b.mp4"])
    }

    @Test func treatsMissingFolderAsEmpty() async throws {
        let service = FileTransferService(runner: ScriptedRunner { _ in output("", error: "ls: x: No such file or directory", code: 1) })
        #expect(try await service.files(in: .movies, serial: "S", using: adb).isEmpty)
    }

    @Test func neverReplacesAFileOnThePhone() async throws {
        let service = FileTransferService(runner: ScriptedRunner { arguments in
            if arguments.contains("ls") { return output("Photo.jpg\nphoto 2.jpg\n") }
            #expect(arguments == ["-s", "S", "push", "/tmp/photo.jpg", "/sdcard/Download/photo 3.jpg"])
            return output("")
        })
        let path = try await service.send(URL(filePath: "/tmp/photo.jpg"), serial: "S", using: adb)
        #expect(path == "/sdcard/Download/photo 3.jpg")
    }

    @Test func numbersNamesWithoutAnEnding() {
        #expect(FileTransferService.freeName(for: "notes") { $0 == "notes" } == "notes 2")
        #expect(FileTransferService.freeName(for: "a.txt") { _ in false } == "a.txt")
    }
}

struct PhoneIdentityTests {
    @Test func findsThePhoneOnItsNewPort() async {
        let service = PhoneIdentityService(runner: ScriptedRunner { arguments in
            switch arguments.first {
            case "devices": output("List of devices attached\n10.0.0.2:1 device model:B\n10.0.0.3:2 device model:A\n10.0.0.4:3 offline\n")
            default: output(arguments[1] == "10.0.0.3:2" ? "PHONE\n" : "OTHER\n")
            }
        })
        #expect(await service.serial(ofPhone: "PHONE", preferring: "10.0.0.3:9", using: adb) == "10.0.0.3:2")
        #expect(await service.serial(ofPhone: "GONE", preferring: "x", using: adb) == nil)
    }
}
