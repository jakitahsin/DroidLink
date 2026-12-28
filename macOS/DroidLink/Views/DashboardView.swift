import SwiftUI

struct DashboardView: View {
    @Environment(DevicesViewModel.self) private var model
    @Binding var isConnecting: Bool

    var body: some View {
        @Bindable var model = model

        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Dashboard")
            .navigationSubtitle(subtitle)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Refresh Devices", systemImage: "arrow.clockwise") {
                        Task { await model.refresh() }
                    }
                    .help("Look for devices again (⌘R)")
                    .disabled(model.isRefreshing)

                    Button("Connect", systemImage: "plus") { isConnecting = true }
                        .help("Connect a phone over Wi-Fi (⌘K)")
                        .disabled(model.installation == nil)
                }
            }
            .labelStyle(.titleAndIcon)
            .alert("The device could not be updated", isPresented: .init(
                get: { model.actionError != nil },
                set: { if !$0 { model.actionError = nil } }
            )) {
                Button("OK") {}
            } message: {
                Text(model.actionError ?? "")
            }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Looking for devices…")
        case .adbMissing:
            ContentUnavailableView {
                Label("ADB is not installed", systemImage: "wrench.and.screwdriver")
            } description: {
                Text("DroidLink uses Android Debug Bridge to talk to your phone. Install Android SDK Platform-Tools, or choose the ADB file in Settings.")
            } actions: {
                Link("Get Platform-Tools", destination: URL(string: "https://developer.android.com/tools/releases/platform-tools")!)
                    .buttonStyle(.borderedProminent)
                refreshButton("Check Again")
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Devices could not be loaded", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message).textSelection(.enabled)
            } actions: {
                refreshButton("Try Again")
            }
        case .loaded where model.devices.isEmpty && model.nearby.isEmpty:
            ContentUnavailableView {
                Label("No Android device connected", systemImage: "iphone.slash")
            } description: {
                if model.isLocalNetworkBlocked {
                    Text("DroidLink cannot look for phones. Allow it in System Settings → Privacy & Security → Local Network.")
                } else {
                    Text("Turn on Wireless debugging on your phone and join the same Wi-Fi network as this Mac. It will appear here automatically.")
                }
            } actions: {
                Button("Connect a Device") { isConnecting = true }
                    .buttonStyle(.borderedProminent)
                refreshButton("Refresh Devices")
            }
        case .loaded:
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach(model.devices) { DeviceCardView(device: $0) }
                    if !model.nearby.isEmpty {
                        Text("Available on Wi-Fi")
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(model.nearby) { NearbyDeviceCardView(device: $0) }
                    }
                }
                .frame(maxWidth: 720)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var subtitle: String {
        model.installation.map { "ADB \($0.version)" } ?? ""
    }

    private func refreshButton(_ title: String) -> some View {
        Button(title) { Task { await model.refresh() } }
            .disabled(model.isRefreshing)
    }
}
