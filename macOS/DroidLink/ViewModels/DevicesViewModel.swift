import Foundation
import Observation

@MainActor
@Observable
final class DevicesViewModel {
    enum Phase: Equatable {
        case loading
        case adbMissing
        case failed(String)
        case loaded
    }

    /// Short summary shown by the connection status indicator.
    enum Summary: Equatable {
        case searching, adbMissing, failed, noDevices, nearbyFound, needsAttention
        case connected(Int)
    }

    private(set) var phase = Phase.loading
    private(set) var devices: [AndroidDevice] = []
    /// True when macOS is stopping the app from looking for phones.
    private(set) var isLocalNetworkBlocked = false
    private var found: [NearbyDevice] = []
    /// Everything ADB lists. A phone can be in it twice: see `showDevices`.
    @ObservationIgnored private var listed: [AndroidDevice] = []
    /// The hardware serial number of each connected entry.
    @ObservationIgnored private var hardwareIDs: [String: String] = [:]
    @ObservationIgnored private let phones: (any PhoneIdentifying)?
    private(set) var installation: ADBInstallation?
    private(set) var isRefreshing = false
    private(set) var busySerials: Set<String> = []
    /// A failed action on a device, shown as an alert.
    var actionError: String?

    @ObservationIgnored private let locator: any ADBLocating
    @ObservationIgnored private let discovery: any DeviceDiscovering
    @ObservationIgnored private let nearbyFinder: any NearbyDeviceFinding
    @ObservationIgnored private let connection: any DeviceConnecting
    @ObservationIgnored private let pairingFinder: any PairingPhoneFinding
    @ObservationIgnored private let customADBPath: @MainActor () -> String?
    @ObservationIgnored private let reconnects: @MainActor () -> Bool
    @ObservationIgnored private let defaults: UserDefaults
    /// Phones the user connected before, by serial number.
    @ObservationIgnored private var remembered: Set<String> {
        didSet { defaults.set(remembered.sorted(), forKey: Self.rememberedKey) }
    }
    @ObservationIgnored private var nextAttempt: [String: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var refreshAgain = false
    private static let rememberedKey = "rememberedPhones"
    /// Where each remembered phone was last connected, for when it cannot be found with Bonjour.
    @ObservationIgnored private var lastAddresses: [String: String] {
        didSet { defaults.set(lastAddresses, forKey: Self.addressesKey) }
    }
    @ObservationIgnored private var isTryingLastAddress = false
    private static let addressesKey = "phoneAddresses"
    /// Counts full refreshes, so a background update can tell that its answer is out of date.
    @ObservationIgnored private var refreshCount = 0

    init(
        locator: any ADBLocating,
        discovery: any DeviceDiscovering,
        nearbyFinder: any NearbyDeviceFinding,
        connection: any DeviceConnecting,
        pairingFinder: any PairingPhoneFinding = PairingPhoneFinder(),
        phones: (any PhoneIdentifying)? = nil,
        customADBPath: @escaping @MainActor () -> String?,
        reconnects: @escaping @MainActor () -> Bool = { false },
        defaults: UserDefaults = .standard
    ) {
        self.locator = locator
        self.discovery = discovery
        self.nearbyFinder = nearbyFinder
        self.connection = connection
        self.pairingFinder = pairingFinder
        self.phones = phones
        self.customADBPath = customADBPath
        self.reconnects = reconnects
        self.defaults = defaults
        remembered = Set(defaults.stringArray(forKey: Self.rememberedKey) ?? [])
        lastAddresses = defaults.dictionary(forKey: Self.addressesKey) as? [String: String] ?? [:]
    }

    var connectedSerials: [String] { devices.filter { $0.state == .connected }.map(\.serial) }

    /// Phones found on Wi-Fi that are not connected.
    var nearby: [NearbyDevice] {
        // Without ADB there is no way to connect to them.
        guard phase == .loaded else { return [] }
        return found.filter { phone in !devices.contains(where: phone.isSamePhone) }
    }

    var summary: Summary {
        switch phase {
        case .loading: return .searching
        case .adbMissing: return .adbMissing
        case .failed: return .failed
        case .loaded:
            let connected = devices.count { $0.state == .connected }
            if connected > 0 { return .connected(connected) }
            if !devices.isEmpty { return .needsAttention }
            return nearby.isEmpty ? .noDevices : .nearbyFound
        }
    }

    func refresh() async {
        // A request made during a refresh runs once more afterwards, so a changed
        // setting or a new connection is never missed.
        guard !isRefreshing else {
            refreshAgain = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            await loadDevices()
        } while refreshAgain
    }

    func watchNearbyDevices() async {
        for await update in nearbyFinder.updates() {
            switch update {
            case .found(let phones):
                found = phones
                isLocalNetworkBlocked = false
                await reconnectRememberedPhones()
            case .blocked:
                found = []
                isLocalNetworkBlocked = true
            }
        }
    }

    /// Keeps the list current without showing a loading state.
    func updateInBackground() async {
        guard let installation, !isRefreshing, busySerials.isEmpty else { return }
        let startedAt = refreshCount
        let result = await Result { try await discovery.devices(using: installation) }
        await identify(result, using: installation)
        // Something newer happened while waiting, so this answer is out of date.
        guard startedAt == refreshCount, !isRefreshing, busySerials.isEmpty, !Task.isCancelled else { return }
        apply(result)
        await reconnectRememberedPhones()
    }

    /// Connects phones that were connected before and are visible again. Disconnecting a phone
    /// by hand forgets it, so it stays disconnected.
    func reconnectRememberedPhones() async {
        guard let installation, reconnects() else { return }
        for device in devices where device.state == .connected && !busySerials.contains(device.serial) {
            guard let phone = found.first(where: { $0.isSamePhone(as: device) }) else { continue }
            // Assign only real changes, because every assignment is saved.
            if !remembered.contains(phone.serialNumber) { remembered.insert(phone.serialNumber) }
        }
        for device in listed where device.state == .connected && !busySerials.contains(device.serial) {
            guard let id = hardwareIDs[device.serial] else { continue }
            if !remembered.contains(id) { remembered.insert(id) }
            if let address = device.address?.description, lastAddresses[id] != address { lastAddresses[id] = address }
        }
        tryLastAddresses(using: installation)
        for phone in nearby where remembered.contains(phone.serialNumber) {
            let now = ContinuousClock.now
            guard now >= nextAttempt[phone.serialNumber] ?? now, busySerials.insert(phone.id).inserted else { continue }
            nextAttempt[phone.serialNumber] = now + .seconds(15)
            // A failure stays silent: nobody asked for this, and it is tried again.
            let connected: Void? = try? await connection.connect(to: phone.address, using: installation)
            busySerials.remove(phone.id)
            if connected != nil { await refresh() } else { nearbyFinder.lookAgain(for: phone.serviceName) }
        }
    }

    /// Runs beside the regular updates, because a phone that is away takes long to fail.
    private func tryLastAddresses(using adb: ADBInstallation) {
        let now = ContinuousClock.now
        let away = lastAddresses.filter { id, _ in
            remembered.contains(id) && !hardwareIDs.values.contains(id)
                && !found.contains { $0.serialNumber == id } && now >= nextAttempt[id] ?? now
        }
        guard !isTryingLastAddress, !away.isEmpty else { return }
        isTryingLastAddress = true
        Task {
            defer { isTryingLastAddress = false }
            for (id, text) in away {
                nextAttempt[id] = .now + .seconds(15)
                guard let address = try? DeviceAddress(text),
                      (try? await connection.connect(to: address, using: adb)) != nil else { continue }
                await refresh()
            }
        }
    }

    func connect(_ nearbyDevice: NearbyDevice) async {
        await perform(id: nearbyDevice.id) { service, adb in
            do {
                try await service.connect(to: nearbyDevice.address, using: adb)
            } catch let error as ADBCommandError {
                nearbyFinder.lookAgain(for: nearbyDevice.serviceName)
                throw NearbyConnectionError(reason: error.message)
            }
        }
    }

    enum PairingStage: Equatable {
        case waiting, pairing, connecting
    }

    /// Waits for a phone to scan the code, then pairs and connects it.
    func pair(
        with code: PairingCode, patience: Duration = .seconds(20), onProgress: (PairingStage) -> Void
    ) async throws {
        guard let installation else { throw ADBLocatorError.notInstalled }
        await connection.prepareForPairing(using: installation)
        let address = try await pairingFinder.address(of: code.serviceName)
        onProgress(.pairing)
        let name = try await connection.pair(with: address, password: code.password, using: installation)
        onProgress(.connecting)
        guard try await connectPaired(name, patience: patience) else { throw PairingError.notConnected }
    }

    /// Pairs with the address and six-digit code shown on the phone. This also works when the
    /// phone cannot be found on Wi-Fi. Returns false when it is paired but not connected.
    func pair(with address: DeviceAddress, code: String, patience: Duration = .seconds(6)) async throws -> Bool {
        guard let installation else { throw ADBLocatorError.notInstalled }
        guard code.wholeMatch(of: /[0-9]{6}/) != nil else { throw PairingError.invalidCode }
        let name = try await connection.pair(with: address, password: code, using: installation)
        return try await connectPaired(name, patience: patience)
    }

    /// ADB can also connect a paired phone by itself.
    private func connectPaired(_ name: String, patience: Duration) async throws -> Bool {
        guard let installation else { return false }
        let deadline = ContinuousClock.now + patience
        repeat {
            await refresh()
            let phone = found.first { $0.serviceName == name }
            if devices.contains(where: { $0.state == .connected && ($0.serial.hasPrefix(name + ".") || phone?.isSamePhone(as: $0) == true) }) {
                return true
            }
            if let phone, busySerials.insert(phone.id).inserted {
                let connected: Void? = try? await connection.connect(to: phone.address, using: installation)
                busySerials.remove(phone.id)
                if connected != nil { continue }
                nearbyFinder.lookAgain(for: name)
            }
            try await Task.sleep(for: .milliseconds(500))
        } while ContinuousClock.now < deadline
        return false
    }

    func connect(to address: DeviceAddress) async throws {
        guard let installation else { throw ADBLocatorError.notInstalled }
        try await connection.connect(to: address, using: installation)
        await refresh()
    }

    func reconnect(_ device: AndroidDevice) async {
        guard let address = device.address else { return }
        await perform(id: device.serial) { service, adb in
            // ADB answers "already connected" for an offline phone, so drop the old link first.
            try? await service.disconnect(serial: device.serial, using: adb)
            try await service.connect(to: address, using: adb)
        }
    }

    func disconnect(_ device: AndroidDevice) async {
        if let phone = found.first(where: { $0.isSamePhone(as: device) }) {
            remembered.remove(phone.serialNumber)
        }
        if let id = hardwareIDs[device.serial] { remembered.remove(id) }
        let serials = serials(of: device)
        await perform(id: device.serial) { service, adb in
            for serial in serials { try await service.disconnect(serial: serial, using: adb) }
        }
    }

    private func perform(
        id: String,
        _ action: (any DeviceConnecting, ADBInstallation) async throws -> Void
    ) async {
        guard let installation, busySerials.insert(id).inserted else { return }
        defer { busySerials.remove(id) }
        do {
            try await action(connection, installation)
        } catch {
            actionError = error.localizedDescription
        }
        await refresh()
    }

    private func loadDevices() async {
        refreshCount += 1
        do {
            let adb = try await locator.locate(customPath: customADBPath())
            installation = adb
            let result = await Result { try await discovery.devices(using: adb) }
            await identify(result, using: adb)
            apply(result)
        } catch {
            installation = nil
            devices = []
            phase = error as? ADBLocatorError == .notInstalled ? .adbMissing : .failed(error.localizedDescription)
        }
    }

    private func apply(_ result: Result<[AndroidDevice], any Error>) {
        switch result {
        case .success(let connected):
            listed = connected
            showDevices()
            if phase != .loaded { phase = .loaded }
        case .failure(let error):
            listed = []
            devices = []
            phase = .failed(error.localizedDescription)
        }
    }

    /// ADB connects a paired phone by its announced name, also when DroidLink just connected it by
    /// address. Such a phone is shown once, or its calls and notifications would arrive twice.
    private func showDevices() {
        let shown = listed.filter { device in
            guard device.address == nil else { return true }
            return !serials(of: device).contains { serial in listed.contains { $0.serial == serial && $0.address != nil } }
        }
        // Assign only real changes, so background updates do not redraw the window.
        if devices != shown { devices = shown }
    }

    private func identify(_ result: Result<[AndroidDevice], any Error>, using adb: ADBInstallation) async {
        guard let phones, let connected = try? result.get().filter({ $0.state == .connected }) else { return }
        hardwareIDs = hardwareIDs.filter { id in connected.contains { $0.serial == id.key } }
        for device in connected where hardwareIDs[device.serial] == nil {
            hardwareIDs[device.serial] = await phones.hardwareID(of: device.serial, using: adb)
        }
    }

    /// Every connected entry ADB has for this phone.
    private func serials(of device: AndroidDevice) -> [String] {
        guard let id = hardwareIDs[device.serial] else { return [device.serial] }
        return hardwareIDs.filter { $0.value == id }.keys.sorted()
    }
}

enum PairingError: LocalizedError {
    case notConnected, invalidCode

    var errorDescription: String? {
        switch self {
        case .notConnected:
            "The phone is paired, but it did not connect. Enter the address from the Wireless debugging page under IP Address."
        case .invalidCode: "Enter the six digits shown on the phone."
        }
    }
}

struct NearbyConnectionError: LocalizedError {
    let reason: String

    var errorDescription: String? {
        "\(reason)\n\nIf this Mac is new to the phone, pair them first: click Connect in the toolbar and scan the QR code."
    }
}

private extension Result where Failure == any Error {
    @MainActor
    init(_ body: @MainActor () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
