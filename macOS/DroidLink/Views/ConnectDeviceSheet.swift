import SwiftUI

struct ConnectDeviceSheet: View {
    private enum Method: String, CaseIterable {
        case qrCode = "QR Code", address = "IP Address"
    }

    @Environment(\.dismiss) private var dismiss
    @State private var method = Method.qrCode

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Connect a device").font(.title2.weight(.semibold))
                Spacer()
                Picker("Method", selection: $method) {
                    ForEach(Method.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            switch method {
            case .qrCode:
                PairingView { dismiss() }
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            case .address:
                AddressView()
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

private struct AddressView: View {
    @Environment(DevicesViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastDeviceAddress") private var lastAddress = ""

    @State private var text = ""
    @State private var errorMessage: String?
    @State private var attempt: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("On the phone, open Settings → System → Developer options → Wireless debugging. Enter the IP address and port shown there.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("IP address and port", text: $text, prompt: Text("For example, 192.168.1.20:37099"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .disabled(attempt != nil)
                .onSubmit(connect)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            Text("The phone must already be paired with this Mac. If it is not, use the QR code.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack {
                if attempt != nil {
                    ProgressView().controlSize(.small)
                    Text("Connecting…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Connect", action: connect)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.isEmpty || attempt != nil)
            }
        }
        .onAppear { text = lastAddress }
        .onDisappear { attempt?.cancel() }
    }

    private func connect() {
        guard attempt == nil else { return }
        errorMessage = nil
        attempt = Task {
            defer { attempt = nil }
            do {
                let address = try DeviceAddress(text)
                try await model.connect(to: address)
                lastAddress = address.description
                dismiss()
            } catch is CancellationError {
                // The sheet was closed, so there is nobody to tell.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
