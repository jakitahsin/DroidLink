import Foundation

enum CallAction: String, Sendable {
    case answer, decline
}

enum PhoneCallError: LocalizedError {
    case missingFile, noButton

    var errorDescription: String? {
        switch self {
        case .missingFile: "A part of DroidLink is missing. Install the app again."
        case .noButton: "The phone did not show the button."
        }
    }
}

protocol CallResponding: Sendable {
    func respond(_ action: CallAction, to call: PhoneNotification, on serial: String, using adb: ADBInstallation) async throws
}

/// Answers and declines calls on the phone.
struct PhoneCallService: CallResponding {
    private static let phonePath = "/data/local/tmp/droidlink-call-button.jar"

    let runner: any ProcessRunning
    var file = Bundle.main.url(forResource: "call-button", withExtension: nil)

    func respond(_ action: CallAction, to call: PhoneNotification, on serial: String, using adb: ADBInstallation) async throws {
        if call.isPhoneApp {
            // Android's own call keys. Without a ringing call they would open or lock the phone, so look first.
            let key = action == .answer ? "KEYCODE_CALL" : "KEYCODE_ENDCALL"
            try await run(["shell", "dumpsys telephony.registry | grep -q mCallState=1 && input keyevent \(key)"], serial, adb)
            return
        }
        guard let file else { throw PhoneCallError.missingFile }
        guard let arguments = Self.buttonArguments(action, for: call) else { throw PhoneCallError.noButton }
        try await run(["push", file.path(percentEncoded: false), Self.phonePath], serial, adb)
        try await run(["shell", "CLASSPATH=\(Self.phonePath)", "app_process", "/", "CallButton"] + arguments, serial, adb)
    }

    /// Names come from the phone and may hold anything, so the phone's shell only gets them as Base64.
    static func buttonArguments(_ action: CallAction, for call: PhoneNotification) -> [String]? {
        let labels = [call.answerLabel, call.declineLabel]
        guard let button = action == .answer ? labels[0] : labels[1],
              call.package.wholeMatch(of: /[A-Za-z0-9._]+/) != nil else { return nil }
        let other = (action == .answer ? labels[1] : labels[0]) ?? ""
        return [call.package, action.rawValue] + [button, other, call.title].map { "'\(Data($0.utf8).base64EncodedString())'" }
    }

    private func run(_ arguments: [String], _ serial: String, _ adb: ADBInstallation) async throws {
        let output = try await runner.run(adb.executable, arguments: ["-s", serial] + arguments, timeout: .seconds(15))
        guard output.exitCode == 0 else {
            throw arguments[0] == "shell" ? PhoneCallError.noButton : ADBCommandError(output)
        }
    }
}
