import Foundation

/// A point in the video picture, together with the picture size it was measured in.
/// The phone ignores points measured in an old size, for example during a rotation.
struct PhonePoint: Equatable, Sendable {
    var x: Int32
    var y: Int32
    var width: UInt16
    var height: UInt16
}

/// Android key codes, from `android.view.KeyEvent`.
enum PhoneKey: UInt32, Sendable {
    case home = 3, back = 4
    case up = 19, down, left, right
    case volumeUp = 24, volumeDown = 25, power = 26
    case shift = 59
    case tab = 61, enter = 66, delete = 67
    case pageUp = 92, pageDown = 93
    case forwardDelete = 112
    case moveHome = 122, moveEnd = 123
    case appSwitch = 187
}

struct KeyModifiers: OptionSet, Sendable {
    let rawValue: UInt32
    static let shift = KeyModifiers(rawValue: 0x1)
    static let alt = KeyModifiers(rawValue: 0x2)
    static let control = KeyModifiers(rawValue: 0x1000)
}

/// Commands understood by scrcpy server 5.2.
enum ControlMessage: Equatable, Sendable {
    enum Action: UInt8, Sendable { case down, up, move }
    enum Finger: Int64, Sendable { case first = -2, second = -3 }
    enum CopyKey: UInt8, Sendable { case none, copy, cut }

    case key(Action, PhoneKey, repeatCount: UInt32 = 0, modifiers: KeyModifiers = [])
    case text(String)
    case touch(Action, Finger, PhonePoint)
    /// Positive values move towards the right and the top.
    case scroll(PhonePoint, horizontal: Double, vertical: Double)
    /// Goes back, or wakes the phone when its screen is off.
    case backOrWake(Action)
    case showNotifications
    case getClipboard(CopyKey)
    case setClipboard(String, paste: Bool)
    case setScreenPower(Bool)
    case rotate
    case resetVideo
    case scanFile(String)

    /// The most text scrcpy accepts in one `text` message, in bytes.
    static let maximumTextLength = 300

    var data: Data {
        var data = Data()
        switch self {
        case .key(let action, let key, let repeatCount, let modifiers):
            data.append(0)
            data.append(action.rawValue)
            data.appendBigEndian(key.rawValue)
            data.appendBigEndian(repeatCount)
            data.appendBigEndian(modifiers.rawValue)
        case .text(let text):
            data.append(1)
            data.append(string: text)
        case .touch(let action, let finger, let point):
            data.append(2)
            data.append(action.rawValue)
            data.appendBigEndian(finger.rawValue)
            data.append(point)
            data.appendBigEndian(action == .up ? 0 : UInt16.max) // pressure
            data.appendBigEndian(UInt32(0)) // mouse button that changed
            data.appendBigEndian(UInt32(0)) // mouse buttons held
        case .scroll(let point, let horizontal, let vertical):
            data.append(3)
            data.append(point)
            data.appendBigEndian(Self.scrollAmount(horizontal))
            data.appendBigEndian(Self.scrollAmount(vertical))
            data.appendBigEndian(UInt32(0))
        case .backOrWake(let action):
            data.append(contentsOf: [4, action.rawValue])
        case .showNotifications:
            data.append(5)
        case .getClipboard(let key):
            data.append(contentsOf: [8, key.rawValue])
        case .setClipboard(let text, let paste):
            data.append(9)
            data.appendBigEndian(UInt64(0)) // no confirmation needed
            data.append(paste ? 1 : 0)
            data.append(string: text)
        case .setScreenPower(let isOn):
            data.append(contentsOf: [10, isOn ? 1 : 0])
        case .rotate:
            data.append(11)
        case .resetVideo:
            data.append(17)
        case .scanFile(let path):
            data.append(22)
            data.append(string: path)
        }
        return data
    }

    /// The protocol stores -16...16 as a signed 16-bit fraction.
    private static func scrollAmount(_ value: Double) -> Int16 {
        Int16(clamping: Int((max(-16, min(16, value)) / 16 * 32768).rounded()))
    }
}

private extension Data {
    mutating func append(string: String) {
        let bytes = Data(string.utf8)
        appendBigEndian(UInt32(bytes.count))
        append(bytes)
    }

    mutating func append(_ point: PhonePoint) {
        appendBigEndian(point.x)
        appendBigEndian(point.y)
        appendBigEndian(point.width)
        appendBigEndian(point.height)
    }
}
