import AppKit
import SwiftUI

@MainActor
protocol CallShowing: AnyObject {
    /// Replaces the calls on the screen. An empty list removes them.
    func show(_ calls: [IncomingCall])
}

/// Shows ringing calls in a small window above everything else, full-screen apps included.
/// A macOS notification would disappear after a few seconds, while the phone is still ringing.
@MainActor
final class CallPanel: CallShowing {
    /// Called with the phone's serial when the user wants to see the phone.
    var onOpen: ((String) -> Void)?
    var onIgnore: ((IncomingCall) -> Void)?

    private var panel: NSPanel?
    private var ringing: Task<Void, Never>?

    func show(_ calls: [IncomingCall]) {
        guard !calls.isEmpty else {
            ringing?.cancel()
            ringing = nil
            panel?.orderOut(nil)
            panel = nil
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        let content = NSHostingView(rootView: CallsView(
            calls: calls,
            open: { [weak self] call in
                self?.onIgnore?(call)
                self?.onOpen?(call.serial)
            },
            ignore: { [weak self] call in self?.onIgnore?(call) }))
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 16, y: screen.maxY - 16))
        }
        // Does not take the keyboard away from the app the user is working in.
        panel.orderFrontRegardless()
        if ringing == nil {
            ringing = Task {
                while !Task.isCancelled {
                    NSSound(named: "Glass")?.play()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        return panel
    }
}

struct CallsView: View {
    let calls: [IncomingCall]
    let open: (IncomingCall) -> Void
    let ignore: (IncomingCall) -> Void

    var body: some View {
        VStack(spacing: 12) {
            ForEach(calls) { call in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "phone.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.green, in: .circle)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(call.caller).font(.headline).lineLimit(1)
                            Text("Incoming call · \(call.notification.appName)")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    HStack {
                        Button("Ignore") { ignore(call) }
                            .help("Hides the call on this Mac. The phone keeps ringing.")
                        Spacer()
                        Button("Open Phone") { open(call) }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }
}
