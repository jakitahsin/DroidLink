import SwiftUI

struct ConnectDeviceSheet: View {
    @Environment(DevicesViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastDeviceAddress") private var lastAddress = ""

    @State private var text = ""
    @State private var errorMessage: String?
    @State private var attempt: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Connect a device").font(.title2.weight(.semibold))
                Text("On the phone, open Settings → System → Developer options → Wireless debugging. Enter the IP address and port shown there.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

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

            Text("The phone must already be paired with this Mac.")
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
        .padding(24)
        .frame(width: 440)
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
