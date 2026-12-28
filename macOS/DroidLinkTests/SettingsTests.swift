import Foundation
import Testing
@testable import DroidLink

@MainActor
struct SettingsTests {
    private let suite = "DroidLinkTests-\(UUID().uuidString)"

    @Test func startsDarkAndRemembersChoices() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = SettingsViewModel(defaults: defaults)
        #expect(first.appearance == .dark)
        #expect(first.customADBPath == nil)
        first.appearance = .light
        first.setCustomADBPath("/some/adb")

        let second = SettingsViewModel(defaults: defaults)
        #expect(second.appearance == .light)
        #expect(second.customADBPath == "/some/adb")
        second.setCustomADBPath(nil)
        #expect(SettingsViewModel(defaults: defaults).customADBPath == nil)
    }

    @Test func remembersMirroringChoices() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = SettingsViewModel(defaults: defaults)
        #expect(first.mirroring == MirroringOptions())
        #expect(first.reconnects)
        #expect(!first.showsNotifications)
        first.mirroring = MirroringOptions(
            quality: .high, playsSound: false, sharesClipboard: false, turnsScreenOff: true, locksWhenDone: true)
        first.reconnects = false
        let second = SettingsViewModel(defaults: defaults)
        #expect(second.mirroring == first.mirroring)
        #expect(!second.reconnects)
    }

    @Test func loadingDoesNotSave() throws {
        let stored = try #require(UserDefaults(suiteName: suite))
        defer { stored.removePersistentDomain(forName: suite) }
        stored.set("/temporary/adb", forKey: "customADBPath")
        stored.set("light", forKey: "appearance")

        let recorder = try #require(RecordingDefaults(suiteName: suite))
        let settings = SettingsViewModel(defaults: recorder)
        #expect(settings.customADBPath == "/temporary/adb")
        #expect(settings.appearance == .light)
        #expect(recorder.savedKeys.isEmpty)
    }
}

private final class RecordingDefaults: UserDefaults {
    var savedKeys: [String] = []

    override func set(_ value: Any?, forKey key: String) { savedKeys.append(key) }
    override func set(_ value: Bool, forKey key: String) { savedKeys.append(key) }
}
