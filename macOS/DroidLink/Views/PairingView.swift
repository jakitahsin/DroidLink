import CoreImage.CIFilterBuiltins
import SwiftUI

/// Shows a QR code and connects the phone that scans it.
struct PairingView: View {
    @Environment(DevicesViewModel.self) private var model
    let onConnect: () -> Void
    let onUseCode: () -> Void

    @State private var code = PairingCode()
    @State private var stage = DevicesViewModel.PairingStage.waiting
    @State private var errorMessage: String?
    @State private var isSlow = false

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            QRCodeView(text: code.text)
                .frame(width: 184, height: 184)
                .opacity(errorMessage == nil && stage == .waiting ? 1 : 0.2)

            VStack(alignment: .leading, spacing: 12) {
                step(1, "On the phone, open **Settings → System → Developer options → Wireless debugging** and turn it on.")
                step(2, "Tap **Pair device with QR code**.")
                step(3, "Point the phone’s camera at this code.")
                Spacer(minLength: 0)
                status
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .task(id: stage) {
            isSlow = false
            guard stage == .waiting, (try? await Task.sleep(for: .seconds(25))) != nil else { return }
            isSlow = true
        }
        .task(id: code) {
            do {
                try await model.pair(with: code) { stage = $0 }
                onConnect()
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Button("Show a New Code") {
                self.errorMessage = nil
                stage = .waiting
                code = PairingCode()
            }
        } else {
            HStack {
                ProgressView().controlSize(.small)
                Text(stage.title).foregroundStyle(.secondary)
            }
            if isSlow {
                Text("Scanned, but nothing happens? The phone may not be visible on this Wi-Fi network.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use a Pairing Code", action: onUseCode)
            }
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").monospacedDigit().foregroundStyle(.secondary)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private extension DevicesViewModel.PairingStage {
    var title: String {
        switch self {
        case .waiting: "Waiting for the phone…"
        case .pairing: "Pairing…"
        case .connecting: "Paired. Connecting…"
        }
    }
}

struct QRCodeView: View {
    let text: String

    var body: some View {
        if let image = Self.image(of: text) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(12)
                // Cameras need dark on light, also in dark mode.
                .background(.white, in: .rect(cornerRadius: 12))
                .accessibilityElement()
                .accessibilityLabel("QR code for pairing a phone")
        }
    }

    static func image(of text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
