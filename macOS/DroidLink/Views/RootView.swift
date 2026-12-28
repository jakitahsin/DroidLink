import SwiftUI

enum AppSection: Hashable {
    case dashboard, settings
}

struct RootView: View {
    @Environment(SettingsViewModel.self) private var settings
    @Environment(DevicesViewModel.self) private var devices
    @Environment(NotificationsViewModel.self) private var notifications
    @Environment(\.openWindow) private var openWindow
    @Binding var section: AppSection?
    @Binding var isConnecting: Bool
    let services: AppServices

    private var notificationPhones: [String] {
        settings.showsNotifications ? devices.connectedSerials : []
    }

    private var clipboardPhones: [String] {
        settings.mirroring.sharesClipboard ? services.clipboard.phonesToWatch(devices.connectedSerials) : []
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(section: $section)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            switch section ?? .dashboard {
            case .dashboard: DashboardView(isConnecting: $isConnecting)
            case .settings: SettingsView()
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .sheet(isPresented: $isConnecting) { ConnectDeviceSheet() }
        .task {
            await devices.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                await devices.updateInBackground()
            }
        }
        .task { await devices.watchNearbyDevices() }
        .task(id: settings.showsNotifications) {
            guard settings.showsNotifications else { return }
            await notifications.start()
        }
        .task(id: notificationPhones) {
            guard let adb = devices.installation else { return }
            await notifications.watch(notificationPhones, using: adb)
        }
        .task(id: clipboardPhones) {
            guard let adb = devices.installation else { return }
            await services.clipboard.watch(clipboardPhones, using: adb)
        }
        .onAppear {
            services.notificationCenter.onOpen = { openWindow(id: WindowID.mirror, value: $0) }
            services.callPanel.onOpen = { serial in
                NSApplication.shared.activate()
                openWindow(id: WindowID.mirror, value: serial)
            }
        }
        .onChange(of: settings.appearance, initial: true) { _, mode in
            // Set on the app so menus, sheets and alerts match the window.
            NSApplication.shared.appearance = mode.nsAppearance
        }
    }
}
