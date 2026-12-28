import SwiftUI

/// One phone's live screen with its controls.
struct MirrorView: View {
    @Environment(DevicesViewModel.self) private var devices
    @State private var model: MirroringViewModel
    @State private var files: FilesViewModel
    @State private var attempt = 0
    @State private var isShowingFiles = false
    @State private var isDropTarget = false
    /// Kept from the start, because the phone leaves the list while it is away.
    @State private var name: String

    private let clipboard: ClipboardViewModel
    @State private var windowID = UUID()

    init(serial: String, services: AppServices) {
        clipboard = services.clipboard
        _model = State(initialValue: services.makeMirroring(serial: serial))
        _files = State(initialValue: services.makeFiles())
        _name = State(initialValue: services.devices.devices.first { $0.serial == serial }?.displayName ?? "Phone")
    }

    var body: some View {
        VStack(spacing: 0) {
            screen
            controls
        }
        .frame(minWidth: 300, minHeight: 260)
        .navigationTitle(name)
        .focusedSceneValue(\.mirroring, model)
        .focusedSceneValue(\.phoneFiles, files)
        .task(id: attempt) { await model.run() }
        .onChange(of: mirroredSerial, initial: true) { clipboard.setMirrored(mirroredSerial, window: windowID) }
        .onDisappear { clipboard.setMirrored(nil, window: windowID) }
        .sheet(isPresented: $isShowingFiles) { PhoneFilesView(model: files, serial: model.serial) }
        .alert("The file could not be copied", isPresented: .init(
            get: { files.error != nil && !isShowingFiles },
            set: { if !$0 { files.error = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(files.error ?? "")
        }
    }

    private var mirroredSerial: String? {
        if case .failed = model.phase { nil } else { model.serial }
    }

    private var screen: some View {
        ZStack {
            Color.black
            PhoneScreenView(model: model, pictureSize: model.pictureSize)
                .opacity(model.phase == .streaming ? 1 : 0.3)
            status
            if isDropTarget {
                message("Drop to copy to the phone's Downloads", symbol: "arrow.down.doc")
            }
        }
        .overlay(alignment: .bottom) {
            if let text = files.progress ?? model.notice {
                Text(text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule)
                    .padding(16)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let urls = urls.filter(\.isFileURL)
            guard !urls.isEmpty, files.progress == nil else { return false }
            Task { await send(urls) }
            return true
        } isTargeted: { isDropTarget = $0 }
    }

    @ViewBuilder private var status: some View {
        switch model.phase {
        case .streaming:
            EmptyView()
        case .starting:
            ProgressView("Starting…").environment(\.colorScheme, .dark)
        case .reconnecting:
            VStack(spacing: 12) {
                ProgressView()
                Text("Connection lost. Trying again…")
                Text("Android turns Wireless debugging off when the Wi-Fi changes. Turn it on again in the phone's Developer options.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .environment(\.colorScheme, .dark)
        case .failed(let reason):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                Text("Mirroring stopped").font(.headline)
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button("Try Again") { attempt += 1 }.buttonStyle(.borderedProminent)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .environment(\.colorScheme, .dark)
        }
    }

    private var controls: some View {
        HStack(spacing: 4) {
            Group {
                control("Back", "chevron.backward") { model.goBack() }
                control("Home (⌘1)", "circle") { model.press(.home) }
                control("App Switcher (⌘2)", "square.on.square") { model.press(.appSwitch) }
            }
            .disabled(model.phase != .streaming)
            Spacer()
            Group {
                control(model.isMuted ? "Unmute on This Mac" : "Mute on This Mac",
                        model.isMuted || model.isSoundUnavailable ? "speaker.slash" : "speaker.wave.2") {
                    model.isMuted.toggle()
                }
                .disabled(model.isSoundUnavailable)
                control("Take Screenshot (⌘S)", "camera") {
                    Task { await model.takeScreenshot(using: files) }
                }
                control("Files on the Phone", "folder") { isShowingFiles = true }
            }
            .disabled(model.phase != .streaming)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func control(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 32, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        // Keyboard input belongs to the phone, not to these buttons.
        .focusable(false)
        .help(title)
        .accessibilityLabel(title)
    }

    private func message(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.headline)
            .padding(20)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(16)
    }

    private func send(_ urls: [URL]) async {
        let paths = await files.send(urls, to: model.serial)
        // Makes new pictures and music appear in the phone's apps at once.
        for path in paths { model.send(.scanFile(path)) }
        if !paths.isEmpty, let result = files.result { model.show(result) }
    }
}
