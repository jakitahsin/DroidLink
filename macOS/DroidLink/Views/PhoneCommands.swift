import SwiftUI

extension FocusedValues {
    @Entry var mirroring: MirroringViewModel?
    @Entry var phoneFiles: FilesViewModel?
}

/// The Phone menu. It acts on the mirroring window in front.
struct PhoneCommands: Commands {
    @FocusedValue(\.mirroring) private var model
    @FocusedValue(\.phoneFiles) private var files

    var body: some Commands {
        CommandMenu("Phone") {
            Group {
                Button("Home") { model?.press(.home) }.keyboardShortcut("1")
                Button("App Switcher") { model?.press(.appSwitch) }.keyboardShortcut("2")
                Button("Back") { model?.goBack() }.keyboardShortcut("[")
                Button("Show Notifications") { model?.send(.showNotifications) }.keyboardShortcut("3")
                Divider()
                Button("Volume Up") { model?.press(.volumeUp) }.keyboardShortcut(.upArrow)
                Button("Volume Down") { model?.press(.volumeDown) }.keyboardShortcut(.downArrow)
                Button(model?.isMuted == true ? "Unmute on This Mac" : "Mute on This Mac") { model?.isMuted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Divider()
                Button("Take Screenshot") {
                    if let model, let files { Task { await model.takeScreenshot(using: files) } }
                }.keyboardShortcut("s")
                Button("Rotate") { model?.send(.rotate) }.keyboardShortcut("r", modifiers: [.command, .shift])
                Button(model?.isPhoneScreenOff == true ? "Turn Phone Screen On" : "Turn Phone Screen Off") {
                    if let model { model.setPhoneScreen(on: model.isPhoneScreenOff) }
                }
                Button("Lock or Wake") { model?.press(.power) }.keyboardShortcut("l")
            }
            .disabled(model?.phase != .streaming)
        }
    }
}

struct DeviceCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let devices: DevicesViewModel
    let connect: () -> Void

    var body: some Commands {
        CommandMenu("Device") {
            Button("Refresh Devices") { Task { await devices.refresh() } }
                .keyboardShortcut("r")
            Button("Connect Device…", action: connect)
                .keyboardShortcut("k")
                .disabled(devices.installation == nil)
            let connected = devices.devices.filter { $0.state == .connected }
            if !connected.isEmpty { Divider() }
            ForEach(connected) { device in
                Button("Mirror \(device.displayName)") { openWindow(id: WindowID.mirror, value: device.serial) }
            }
        }
    }
}
