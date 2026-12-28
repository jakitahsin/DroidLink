import SwiftUI

@main
struct DroidLinkApp: App {
    @State private var settings: SettingsViewModel
    @State private var devices: DevicesViewModel
    @State private var section: AppSection? = .dashboard
    @State private var isConnecting = false

    /// The one place where services are created and handed to the view models.
    init() {
        let runner = ProcessRunner()
        let settings = SettingsViewModel()
        _settings = State(initialValue: settings)
        _devices = State(initialValue: DevicesViewModel(
            locator: ADBLocator(runner: runner),
            discovery: DeviceDiscoveryService(runner: runner),
            nearbyFinder: NearbyDeviceBrowser(),
            connection: DeviceConnectionService(runner: runner),
            customADBPath: { settings.customADBPath }
        ))
    }

    var body: some Scene {
        // A single window: every view shows the same phones, so duplicates would add nothing.
        Window("DroidLink", id: "main") {
            RootView(section: $section, isConnecting: $isConnecting)
                .environment(settings)
                .environment(devices)
        }
        .defaultSize(width: 940, height: 620)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { section = .settings }
                    .keyboardShortcut(",")
                    .disabled(isConnecting)
            }
            CommandMenu("Device") {
                Button("Refresh Devices") { Task { await devices.refresh() } }
                    .keyboardShortcut("r")
                Button("Connect Device…") {
                    section = .dashboard
                    isConnecting = true
                }
                .keyboardShortcut("k")
                .disabled(devices.installation == nil)
            }
        }
    }
}
