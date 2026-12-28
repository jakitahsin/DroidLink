import SwiftUI

/// A coloured symbol with a text label. The symbol changes too, so colour is never the only cue.
struct StatusBadge: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .font(.callout)
        .lineLimit(1)
    }
}

extension StatusBadge {
    init(summary: DevicesViewModel.Summary) {
        switch summary {
        case .searching: self.init(title: "Looking for devices", symbol: "circle.dotted", color: .secondary)
        case .adbMissing: self.init(title: "ADB not found", symbol: "exclamationmark.triangle.fill", color: .orange)
        case .failed: self.init(title: "Something went wrong", symbol: "xmark.circle.fill", color: .red)
        case .noDevices: self.init(title: "No device connected", symbol: "circle", color: .secondary)
        case .nearbyFound: self.init(title: "Device available", symbol: "wifi", color: .accentColor)
        case .needsAttention: self.init(title: "Device needs attention", symbol: "exclamationmark.circle.fill", color: .orange)
        case .connected(let count):
            self.init(title: count == 1 ? "Connected" : "\(count) devices connected",
                      symbol: "checkmark.circle.fill", color: .green)
        }
    }

    init(state: AndroidDevice.State) {
        switch state {
        case .connected: self.init(title: "Connected", symbol: "checkmark.circle.fill", color: .green)
        case .offline: self.init(title: "Offline", symbol: "wifi.slash", color: .secondary)
        case .unauthorized: self.init(title: "Permission needed", symbol: "lock.fill", color: .orange)
        case .connecting: self.init(title: "Connecting", symbol: "circle.dotted", color: .secondary)
        case .other(let value): self.init(title: value.capitalized, symbol: "questionmark.circle", color: .orange)
        }
    }
}
