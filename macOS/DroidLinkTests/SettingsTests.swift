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

    @Test func loadingDoesNotSave() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Registered values are readable but not saved, like values passed at launch.
        defaults.register(defaults: ["customADBPath": "/temporary/adb", "appearance": "light"])

        let settings = SettingsViewModel(defaults: defaults)
        #expect(settings.customADBPath == "/temporary/adb")
        #expect(settings.appearance == .light)
        let saved = defaults.persistentDomain(forName: suite) ?? [:]
        #expect(saved.isEmpty)
    }
}
