import Foundation

enum MirroringQuality: String, CaseIterable, Identifiable, Sendable {
    case low, balanced, high

    var id: Self { self }

    var title: String {
        switch self {
        case .low: "Low, for slow Wi-Fi"
        case .balanced: "Balanced"
        case .high: "High"
        }
    }

    /// The longest side of the picture in pixels. Zero keeps the phone's own size.
    var maximumSize: Int {
        switch self {
        case .low: 1024
        case .balanced: 1600
        case .high: 0
        }
    }

    var bitRate: Int {
        switch self {
        case .low: 3_000_000
        case .balanced: 8_000_000
        case .high: 16_000_000
        }
    }
}

struct MirroringOptions: Equatable, Sendable {
    var quality = MirroringQuality.balanced
    var playsSound = true
    var sharesClipboard = true
    var turnsScreenOff = false
    var locksWhenDone = false

    /// Settings for the server, in its `name=value` format.
    var serverArguments: [String] {
        [
            "tunnel_forward=true",
            "max_size=\(quality.maximumSize)",
            "video_bit_rate=\(quality.bitRate)",
            "audio=\(playsSound)",
            // Uncompressed sound needs about 1.5 Mbit/s and adds no decoding delay.
            "audio_codec=raw",
            "clipboard_autosync=\(sharesClipboard)",
            "power_off_on_close=\(locksWhenDone)",
            // Stops the phone from falling asleep while it is being mirrored.
            "keep_active=true",
        ]
    }
}
