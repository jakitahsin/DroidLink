import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    private enum Key {
        static let appearance = "appearance"
        static let customADBPath = "customADBPath"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    /// `nil` means DroidLink finds ADB by itself.
    private(set) var customADBPath: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Key.appearance).flatMap(AppearanceMode.init) ?? .dark
        customADBPath = defaults.string(forKey: Key.customADBPath)
    }

    /// Saving is a separate step because a `didSet` on an observed optional also runs
    /// during `init`, which would write settings that were only being read.
    func setCustomADBPath(_ path: String?) {
        customADBPath = path
        defaults.set(path, forKey: Key.customADBPath)
    }
}
