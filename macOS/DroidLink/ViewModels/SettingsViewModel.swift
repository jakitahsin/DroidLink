import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    private enum Key {
        static let appearance = "appearance"
        static let customADBPath = "customADBPath"
        static let quality = "mirroringQuality"
        static let playsSound = "playsSound"
        static let sharesClipboard = "sharesClipboard"
        static let turnsScreenOff = "turnsScreenOff"
        static let locksWhenDone = "locksWhenDone"
        static let reconnects = "reconnects"
        static let showsNotifications = "showsNotifications"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    var mirroring: MirroringOptions {
        didSet {
            defaults.set(mirroring.quality.rawValue, forKey: Key.quality)
            defaults.set(mirroring.playsSound, forKey: Key.playsSound)
            defaults.set(mirroring.sharesClipboard, forKey: Key.sharesClipboard)
            defaults.set(mirroring.turnsScreenOff, forKey: Key.turnsScreenOff)
            defaults.set(mirroring.locksWhenDone, forKey: Key.locksWhenDone)
        }
    }

    var reconnects: Bool {
        didSet { defaults.set(reconnects, forKey: Key.reconnects) }
    }

    /// Off by default, because messages from the phone become visible on the Mac.
    var showsNotifications: Bool {
        didSet { defaults.set(showsNotifications, forKey: Key.showsNotifications) }
    }

    /// `nil` means DroidLink finds ADB by itself.
    private(set) var customADBPath: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Key.appearance).flatMap(AppearanceMode.init) ?? .dark
        func flag(_ key: String, default value: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? value }
        mirroring = MirroringOptions(
            quality: defaults.string(forKey: Key.quality).flatMap(MirroringQuality.init) ?? .balanced,
            playsSound: flag(Key.playsSound, default: true),
            sharesClipboard: flag(Key.sharesClipboard, default: true),
            turnsScreenOff: flag(Key.turnsScreenOff, default: false),
            locksWhenDone: flag(Key.locksWhenDone, default: false))
        reconnects = flag(Key.reconnects, default: true)
        showsNotifications = flag(Key.showsNotifications, default: false)
        customADBPath = defaults.string(forKey: Key.customADBPath)
    }

    /// Saving is a separate step because a `didSet` on an observed optional also runs
    /// during `init`, which would write settings that were only being read.
    func setCustomADBPath(_ path: String?) {
        customADBPath = path
        defaults.set(path, forKey: Key.customADBPath)
    }
}
