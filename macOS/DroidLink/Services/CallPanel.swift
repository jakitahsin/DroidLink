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
    var onRespond: ((CallAction, IncomingCall) -> Void)?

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
        let content = ClickableHostingView(rootView: CallsView(
            calls: calls,
            respond: { [weak self] action, call in self?.onRespond?(action, call) },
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
        if !calls.contains(where: { $0.state == .ringing }) {
            ringing?.cancel()
            ringing = nil
        } else if ringing == nil {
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
        panel.title = "Incoming call"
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

/// The panel never becomes the active window, and by default the first click would only activate it.
private final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// macOS shows its own coloured buttons in grey in a window that is not active, like this one.
private struct CallButtonStyle: ButtonStyle {
    let color: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(color.mix(with: .black, by: configuration.isPressed ? 0.4 : 0.25), in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.5)
    }
}

struct CallsView: View {
    let calls: [IncomingCall]
    let respond: (CallAction, IncomingCall) -> Void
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
                            Text(status(of: call))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Button("Hide", systemImage: "xmark") { ignore(call) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Hides the call on this Mac. The phone keeps ringing.")
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Open Phone") { open(call) }
                        Spacer()
                        Group {
                            if call.notification.canDecline {
                                Button("Decline") { respond(.decline, call) }.buttonStyle(CallButtonStyle(color: .red))
                            }
                            if call.notification.canAnswer {
                                Button("Answer") { respond(.answer, call) }.buttonStyle(CallButtonStyle(color: .green))
                            }
                        }
                        .disabled(call.state == .answering || call.state == .declining)
                    }
                    .controlSize(.large)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }

    private func status(of call: IncomingCall) -> String {
        switch call.state {
        case .ringing: "Incoming call · \(call.notification.appName)"
        case .answering: "Answering… Talk on your phone."
        case .declining: "Declining…"
        case .failed(.answer): "Couldn’t answer. Try again, or use your phone."
        case .failed(.decline): "Couldn’t decline. Try again, or use your phone."
        }
    }
}
