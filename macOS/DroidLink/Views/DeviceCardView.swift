import SwiftUI

struct DeviceCardView: View {
    @Environment(DevicesViewModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let device: AndroidDevice

    private var isBusy: Bool { model.busySerials.contains(device.serial) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "iphone")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.tint)
                    .frame(width: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.displayName).font(.title2.weight(.semibold))
                    StatusBadge(state: device.state)
                }
                Spacer()
                actions
            }

            if let advice {
                Text(advice).foregroundStyle(.secondary)
            }

            Divider()

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 8) {
                detail("Connection", device.transport.rawValue)
                detail(device.address == nil ? "Serial" : "Address", device.serial)
                if let product = device.product { detail("Product", product) }
                if let codename = device.codename, codename != device.product { detail("Codename", codename) }
            }
        }
        .padding(20)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(.separator)
        }
    }

    @ViewBuilder private var actions: some View {
        if isBusy { ProgressView().controlSize(.small) }
        if device.state == .connected {
            Button("Mirror Screen") { openWindow(id: WindowID.mirror, value: device.serial) }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
        }
        if device.transport == .wireless {
            if device.state == .offline, device.address != nil {
                Button("Connect") { Task { await model.reconnect(device) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(isBusy)
            }
            Button("Disconnect") { Task { await model.disconnect(device) } }
                .disabled(isBusy)
        }
    }

    private var advice: String? {
        switch device.state {
        case .unauthorized:
            "Unlock the phone and tap Allow on the debugging message, then refresh."
        case .offline:
            "The phone is not responding. Wake it and check that Wireless debugging is still on."
        case .connected where device.transport == .usb:
            "Connected by cable. Unplug the phone to disconnect it."
        default: nil
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}
