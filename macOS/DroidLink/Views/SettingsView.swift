import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(SettingsViewModel.self) private var settings
    @Environment(DevicesViewModel.self) private var devices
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
