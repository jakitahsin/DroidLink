import Foundation

/// Creates every service once and hands them to the view models.
@MainActor
final class AppServices {
    let settings: SettingsViewModel
    let devices: DevicesViewModel
    let notifications: NotificationsViewModel
    let clipboard: ClipboardViewModel
    let notificationCenter = MacNotificationCenter()
    let callPanel = CallPanel()
    private let runner = ProcessRunner()

    init() {
        let settings = SettingsViewModel()
        self.settings = settings
        devices = DevicesViewModel(
            locator: ADBLocator(runner: runner),
            discovery: DeviceDiscoveryService(runner: runner),
            nearbyFinder: NearbyDeviceBrowser(),
            connection: DeviceConnectionService(runner: runner),
            phones: PhoneIdentityService(runner: runner),
            customADBPath: { settings.customADBPath },
            reconnects: { settings.reconnects })
        clipboard = ClipboardViewModel(server: ScrcpyServer(runner: runner))
        notifications = NotificationsViewModel(
            reader: PhoneNotificationService(runner: runner), center: notificationCenter, calls: callPanel,
            responder: PhoneCallService(runner: runner))
        callPanel.onRespond = { [notifications] action, call in Task { await notifications.respond(action, to: call) } }
        callPanel.onIgnore = { [notifications] in notifications.ignore($0) }
    }

    func makeMirroring(serial: String) -> MirroringViewModel {
        MirroringViewModel(
            serial: serial,
            server: ScrcpyServer(runner: runner),
            phones: PhoneIdentityService(runner: runner),
            adb: { [devices] in devices.installation },
            options: { [settings] in settings.mirroring },
            reconnects: { [settings] in settings.reconnects })
    }

    func makeFiles() -> FilesViewModel {
        FilesViewModel(service: FileTransferService(runner: runner), adb: { [devices] in devices.installation })
    }
}
