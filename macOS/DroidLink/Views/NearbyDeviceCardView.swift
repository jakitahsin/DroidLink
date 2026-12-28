import SwiftUI

struct NearbyDeviceCardView: View {
    @Environment(DevicesViewModel.self) private var model
    let device: NearbyDevice

    private var isBusy: Bool { model.busySerials.contains(device.id) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi")
                .font(.system(size: 22))
                .foregroundStyle(.tint)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Android device \(device.serialNumber)").font(.headline)
                Text(device.address.description)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            if isBusy { ProgressView().controlSize(.small) }
            Button("Connect") { Task { await model.connect(device) } }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
        }
        .padding(20)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(.separator)
        }
    }
}
