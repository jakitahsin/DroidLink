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
    private func record(_ name: String, importance: Int = 3, flags: String = "0x0", extras: String) -> String {
        """
            NotificationRecord(0x05: pkg=com.example.\(name) user=UserHandle{0} id=1 tag=t importance=\(importance) key=0|\(name): Notification(channel=x))
              uid=2000 userId=0
              flags=\(flags)
              key=0|\(name)
              notification=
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

    @Test func namesApps() {
        func name(_ package: String) -> String { PhoneNotification(key: "", package: package, title: "", text: "").appName }
        #expect(name("com.whatsapp") == "Whatsapp")
        #expect(name("com.instagram.android") == "Instagram")
    }
}

@MainActor
struct NotificationsViewModelTests {
    private final class Center: NotificationShowing {
        var shown: [String] = []
        func requestPermission() async -> Bool { true }
        func show(_ notification: PhoneNotification, from serial: String) { shown.append(notification.text) }
    }

    @MainActor private final class Reader: PhoneNotificationReading {
        var texts = ["old"]
        func notifications(of serial: String, using adb: ADBInstallation) async throws -> [PhoneNotification] {
            texts.map { PhoneNotification(key: "k", package: "p", title: "t", text: $0) }
        }
    }

    @Test func showsOnlyNewNotificationsOnce() async {
        let center = Center(), reader = Reader()
        let model = NotificationsViewModel(reader: reader, center: center)
        await model.start()
        await model.check(["A"], using: adb)
        #expect(center.shown.isEmpty)
        reader.texts = ["old", "new"]
        await model.check(["A"], using: adb)
        await model.check(["A"], using: adb)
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
