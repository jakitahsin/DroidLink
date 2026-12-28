import SwiftUI

enum WindowID {
    static let main = "main"
    static let mirror = "mirror"
}

@main
struct DroidLinkApp: App {
    @State private var services = AppServices()
    @State private var section: AppSection? = .dashboard
    @State private var isConnecting = false

    var body: some Scene {
        // A single window: every view shows the same phones, so duplicates would add nothing.
        Window("DroidLink", id: WindowID.main) {
            RootView(section: $section, isConnecting: $isConnecting, services: services)
                .environment(services.settings)
                .environment(services.devices)
                .environment(services.notifications)
        }
        .defaultSize(width: 940, height: 620)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { section = .settings }
                    .keyboardShortcut(",")
                    .disabled(isConnecting)
            }
            DeviceCommands(devices: services.devices) {
                section = .dashboard
                isConnecting = true
            }
            PhoneCommands()
        }

        // One window for each phone. Opening the same phone again brings its window forward.
        WindowGroup("Phone", id: WindowID.mirror, for: String.self) { $serial in
            if let serial {
                MirrorView(serial: serial, services: services)
                    .environment(services.devices)
            }
        }
        .defaultSize(width: 380, height: 780)
        .restorationBehavior(.disabled)
        .commandsRemoved()
    }
}
