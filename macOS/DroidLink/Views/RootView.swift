import SwiftUI

enum AppSection: Hashable {
    case dashboard, settings
}

struct RootView: View {
    @Environment(SettingsViewModel.self) private var settings
    @Environment(DevicesViewModel.self) private var devices
    @Binding var section: AppSection?
    @Binding var isConnecting: Bool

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
        .onChange(of: settings.appearance, initial: true) { _, mode in
            // Set on the app so menus, sheets and alerts match the window.
            NSApplication.shared.appearance = mode.nsAppearance
        }
    }
}
