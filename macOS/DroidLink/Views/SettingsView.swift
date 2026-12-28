import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(SettingsViewModel.self) private var settings
    @Environment(DevicesViewModel.self) private var devices
    @Environment(NotificationsViewModel.self) private var notifications
    @State private var isChoosingADB = false

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                }
            }

            Section {
                Picker("Picture quality", selection: $settings.mirroring.quality) {
                    ForEach(MirroringQuality.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Play the phone's sound on this Mac", isOn: $settings.mirroring.playsSound)
                Toggle("Turn off the phone's screen while mirroring", isOn: $settings.mirroring.turnsScreenOff)
                Toggle("Lock the phone when mirroring ends", isOn: $settings.mirroring.locksWhenDone)
            } header: {
                Text("Mirroring")
            } footer: {
                Text("Changes apply the next time you start mirroring.")
            }

            Section {
                Toggle("Reconnect automatically", isOn: $settings.reconnects)
                Toggle("Copy the phone's clipboard to this Mac", isOn: $settings.mirroring.sharesClipboard)
                Toggle("Show phone notifications and calls on this Mac", isOn: $settings.showsNotifications)
                if settings.showsNotifications, notifications.isBlocked {
                    Text("macOS is blocking these. Allow DroidLink in System Settings → Notifications.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Phone and Mac")
            } footer: {
                Text("Text you copy on the phone, passwords included, and notifications arrive while a phone is connected and the DroidLink window is open.")
            }

            Section {
                LabeledContent("Status") {
                    if devices.isRefreshing {
                        Text("Checking…")
                    } else if let version = devices.installation?.version {
                        StatusBadge(title: "Working, version \(version)", symbol: "checkmark.circle.fill", color: .green)
                    } else {
                        StatusBadge(title: "Not working", symbol: "exclamationmark.triangle.fill", color: .orange)
                    }
                }
                LabeledContent("Location") {
                    Text(devices.installation?.executable.path(percentEncoded: false)
                         ?? settings.customADBPath ?? "Not found")
                        .textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    if settings.customADBPath != nil {
                        Button("Find Automatically") { useADB(at: nil) }
                    }
                    Button("Choose ADB…") { isChoosingADB = true }
                }
            } header: {
                Text("Android Debug Bridge")
            } footer: {
                Text("DroidLink checks the Android SDK and Homebrew folders automatically. Choose a file only if yours is somewhere else.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .fileImporter(isPresented: $isChoosingADB, allowedContentTypes: [.unixExecutable]) { result in
            if case .success(let url) = result { useADB(at: url.path(percentEncoded: false)) }
        }
    }

    private func useADB(at path: String?) {
        settings.setCustomADBPath(path)
        Task { await devices.refresh() }
    }
}
