import Foundation

/// Reads the output of `dumpsys notification --noredact`.
enum NotificationParser {
    static func parse(_ output: String) -> [PhoneNotification] {
        var found: [PhoneNotification] = []
        var record: Record?
        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("NotificationRecord(") {
                add(record)
                record = Record(header: text)
            } else {
                record?.read(text)
            }
        }
        add(record)
        return found

        func add(_ record: Record?) {
            if let notification = record?.notification { found.append(notification) }
        }
    }

    private struct Record {
        private static let ongoing = 0x2, highPriority = 0x80, groupSummary = 0x200

        private var key: String?
        private let package: String
        private let importance: Int
        private let isCall: Bool
        private var hasFullScreen = false
        private var actions: [String] = []
        private var flags = 0
        private var isReadingExtras = false
        private var field: String?
        private var values: [String: String] = [:]

        init?(header: String) {
            guard let match = header.firstMatch(of: /pkg=(\S+) .*?importance=(-?\d+)/) else { return nil }
            package = String(match.1)
            importance = Int(match.2) ?? 0
            isCall = header.contains(" category=call ")
        }

        mutating func read(_ line: String) {
            if isReadingExtras {
                if line == "}" {
                    isReadingExtras = false
                } else if let match = line.firstMatch(of: /^(android\.[A-Za-z.]+)=(.*)$/) {
                    field = String(match.1)
                    values[field!] = String(match.2)
                } else if let field {
                    // A message can continue on the next line.
                    values[field]? += "\n" + line
                }
            } else if line == "extras={" {
                isReadingExtras = true
            } else if isCall, let match = line.firstMatch(of: #/^\[\d+\] "(.*)" -> /#) {
                actions.append(String(match.1))
            } else if line.hasPrefix("fullscreenIntent="), line != "fullscreenIntent=null" {
                hasFullScreen = true
            } else if key == nil, line.hasPrefix("key=") {
                key = String(line.dropFirst(4))
            } else if line.hasPrefix("flags=0x"), flags == 0 {
                flags = Int(line.dropFirst(8), radix: 16) ?? 0
            }
        }

        /// The button that takes a call, in English and Bangla.
        private static let answers = ["answer", "accept", "উত্তর", "গ্রহণ", "ধরুন"]
        private static let declines = ["decline", "reject", "প্রত্যাখ্যান", "বাতিল", "কেটে"]

        private func action(_ words: [String]) -> String? {
            actions.first { action in words.contains { action.lowercased().contains($0) } }
        }

        /// Every app keeps a notification during a call as well. Only a ringing call has a button to
        /// answer it. Messenger stops asking for the whole screen while it is still ringing, so that
        /// sign is only used when the buttons say nothing. Call type 1 is Android's own "incoming".
        private var isRinging: Bool {
            guard isCall else { return false }
            if let type = values["android.callType"] { return type == "Integer (1)" }
            if action(Self.answers) != nil { return true }
            return hasFullScreen || flags & Self.highPriority != 0
        }

        var notification: PhoneNotification? {
            if let key, isRinging {
                return PhoneNotification(
                    key: key, package: package, title: value("android.title"), text: value("android.text"), isIncomingCall: true,
                    answerLabel: action(Self.answers), declineLabel: action(Self.declines))
            }
            // Music players, downloads and silent notifications would only be noise on the Mac.
            guard let key, importance >= 3, flags & (Self.ongoing | Self.groupSummary) == 0 else { return nil }
            let title = value("android.title"), text = value("android.text")
            guard !title.isEmpty || !text.isEmpty else { return nil }
            return PhoneNotification(key: key, package: package, title: title, text: text)
        }

        /// Values look like `String (Hello)` or `SpannableString (Hello)`.
        private func value(_ name: String) -> String {
            guard let raw = values[name], let match = raw.wholeMatch(of: /(?s)\w*String \((.*)\)/) else { return "" }
            return String(match.1)
        }
    }
}
