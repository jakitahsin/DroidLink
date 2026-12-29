import SwiftUI

/// Pairs with the six-digit code shown on the phone.
struct PairingCodeView: View {
    @Environment(DevicesViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onConnect: () -> Void
    /// Called with the phone's IP address when it is paired, but its connection port is unknown.
    let onPair: (String) -> Void

    @State private var address = ""
    @State private var code = ""
    @State private var errorMessage: String?
    @State private var attempt: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("On the phone, open Settings → System → Developer options → Wireless debugging and tap **Pair device with pairing code**. Keep that window open and copy what it shows.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 12) {
                GridRow {
                    Text("Wi-Fi pairing code")
                    TextField("Wi-Fi pairing code", text: $code, prompt: Text("6 digits"))
                }
                GridRow {
                    Text("IP address and port")
                    TextField("IP address and port", text: $address, prompt: Text("For example, 192.168.1.20:41234"))
                }
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)
            .disabled(attempt != nil)
            .onSubmit(pair)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            HStack {
                if attempt != nil {
                    ProgressView().controlSize(.small)
                    Text("Pairing…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Pair", action: pair)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.isEmpty || code.isEmpty || attempt != nil)
            }
        }
        .onDisappear { attempt?.cancel() }
    }

    private func pair() {
        guard attempt == nil else { return }
        errorMessage = nil
        attempt = Task {
            defer { attempt = nil }
            do {
                let address = try DeviceAddress(address)
                let digits = code.filter { !$0.isWhitespace }
                if try await model.pair(with: address, code: digits) { onConnect() } else { onPair(address.host) }
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }
}
