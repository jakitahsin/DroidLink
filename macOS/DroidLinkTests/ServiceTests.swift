import Foundation
import Testing
@testable import DroidLink

private struct FakeRunner: ProcessRunning {
    let handler: @Sendable (URL, [String]) throws -> ProcessOutput
    func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessOutput {
        try handler(executable, arguments)
    }
}

private func output(_ text: String, error: String = "", code: Int32 = 0) -> ProcessOutput {
    ProcessOutput(exitCode: code, standardOutput: text, standardError: error)
}

private let adb = ADBInstallation(executable: URL(filePath: "/fake/adb"), version: "1")

struct ProcessRunnerTests {
    private let shell = URL(filePath: "/bin/sh")

    @Test func capturesOutputAndExitCode() async throws {
        let result = try await ProcessRunner().run(
            shell, arguments: ["-c", "echo out; echo err >&2; exit 3"], timeout: .seconds(5))
        #expect(result == output("out\n", error: "err\n", code: 3))
    }

    @Test func passesArgumentsWithoutInterpretingThem() async throws {
        let result = try await ProcessRunner().run(
            URL(filePath: "/bin/echo"), arguments: ["$HOME; ls"], timeout: .seconds(5))
        #expect(result.standardOutput == "$HOME; ls\n")
    }

    @Test func handlesOutputLargerThanAPipe() async throws {
        let result = try await ProcessRunner().run(
            URL(filePath: "/usr/bin/seq"), arguments: ["100000"], timeout: .seconds(10))
        #expect(result.standardOutput.hasSuffix("100000\n"))
    }

    @Test func doesNotWaitForBackgroundServer() async throws {
        let start = ContinuousClock.now
        _ = try await ProcessRunner().run(shell, arguments: ["-c", "sleep 8 & echo done"], timeout: .seconds(5))
        #expect(ContinuousClock.now - start < .seconds(4))
    }

    @Test func stopsAtTheTimeLimit() async {
        await #expect(throws: ProcessRunnerError.timedOut(seconds: 1)) {
            try await ProcessRunner().run(URL(filePath: "/bin/sleep"), arguments: ["20"], timeout: .seconds(1))
        }
    }

    @Test func stopsWhenCancelled() async throws {
        let start = ContinuousClock.now
        let task = Task {
            try await ProcessRunner().run(URL(filePath: "/bin/sleep"), arguments: ["20"], timeout: .seconds(30))
        }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func reportsMissingProgram() async {
        await #expect(throws: ProcessRunnerError.self) {
            try await ProcessRunner().run(URL(filePath: "/no/such/file"), arguments: [], timeout: .seconds(5))
        }
    }
}

struct ADBServiceTests {
    private let version = "Android Debug Bridge version 1.0.41\nVersion 37.0.3-16887417\n"

    @Test func locatorReadsVersion() async throws {
        let locator = ADBLocator(runner: FakeRunner { [version] _, _ in output(version) })
        // Any real executable passes the file check; the fake runner supplies the answer.
        #expect(try await locator.locate(customPath: "/bin/echo").version == "37.0.3")
    }

    @Test func locatorRejectsOtherPrograms() async {
        let locator = ADBLocator(runner: ProcessRunner())
        await #expect(throws: ADBLocatorError.invalidCustomPath("/bin/echo")) {
            try await locator.locate(customPath: "/bin/echo")
        }
    }

    @Test func locatorReportsMissingADB() async {
        let locator = ADBLocator(
            runner: FakeRunner { _, _ in output("something else") },
            environment: [:], homeDirectory: URL(filePath: "/no/home"))
        await #expect(throws: ADBLocatorError.notInstalled) { try await locator.locate(customPath: nil) }
    }

    @Test func discoverySendsSeparateArguments() async throws {
        let service = DeviceDiscoveryService(runner: FakeRunner { url, arguments in
            #expect(url == adb.executable)
            #expect(arguments == ["devices", "-l"])
            return output("List of devices attached\n")
        })
        #expect(try await service.devices(using: adb).isEmpty)
    }

    @Test func discoveryReportsADBError() async {
        let service = DeviceDiscoveryService(runner: FakeRunner { _, _ in output("", error: "adb: broken\n", code: 1) })
        let error = await #expect(throws: ADBCommandError.self) { try await service.devices(using: adb) }
        #expect(error?.message == "adb: broken")
        #expect(ADBCommandError(output("", error: "adb: device 'A' not found", code: 1)).message == "The phone is no longer connected.")
    }

    @Test func connectTreatsFailureMessageAsError() async throws {
        let address = try DeviceAddress("192.168.1.20:5555")
        let failing = DeviceConnectionService(runner: FakeRunner { _, _ in
            output("failed to connect to '192.168.1.20:5555': Connection refused\n")
        })
        await #expect(throws: ADBCommandError.self) { try await failing.connect(to: address, using: adb) }
        let working = DeviceConnectionService(runner: FakeRunner { _, arguments in
            #expect(arguments == ["connect", "192.168.1.20:5555"])
            return output("connected to 192.168.1.20:5555\n")
        })
        try await working.connect(to: address, using: adb)
    }
}

@MainActor
struct DevicesViewModelTests {
    private struct Fake: ADBLocating, DeviceDiscovering, NearbyDeviceFinding, DeviceConnecting {
        var located: Result<ADBInstallation, any Error> = .success(adb)
        var found: Result<[AndroidDevice], any Error> = .success([])
        var nearby: [NearbyDevice] = []
        var blocked = false
        var connectError: ADBCommandError?
        func locate(customPath: String?) async throws -> ADBInstallation { try located.get() }
        func devices(using adb: ADBInstallation) async throws -> [AndroidDevice] { try found.get() }
        func updates() -> AsyncStream<NearbyUpdate> {
            AsyncStream { $0.yield(blocked ? .blocked : .found(nearby)); $0.finish() }
        }
        func connect(to address: DeviceAddress, using adb: ADBInstallation) async throws {
            if let connectError { throw connectError }
        }
        func disconnect(serial: String, using adb: ADBInstallation) async throws {}
    }

    private func model(_ fake: Fake) -> DevicesViewModel {
        DevicesViewModel(locator: fake, discovery: fake, nearbyFinder: fake, connection: fake, customADBPath: { nil })
    }

    private func phone(_ state: AndroidDevice.State) -> AndroidDevice {
        AndroidDevice(serial: "192.168.1.20:5555", state: state)
    }

    @Test func movesThroughStates() async {
        let empty = model(Fake())
        #expect(empty.summary == .searching)
        await empty.refresh()
        #expect(empty.summary == .noDevices)
        #expect(!empty.isRefreshing)

        let missing = model(Fake(located: .failure(ADBLocatorError.notInstalled)))
        await missing.refresh()
        #expect(missing.phase == .adbMissing)

        let failing = model(Fake(found: .failure(ADBCommandError(output("", error: "bad", code: 1)))))
        await failing.refresh()
        #expect(failing.phase == .failed("bad"))
        #expect(failing.installation == adb)

        let connected = model(Fake(found: .success([phone(.connected)])))
        await connected.refresh()
        #expect(connected.summary == .connected(1))

        let locked = model(Fake(found: .success([phone(.unauthorized)])))
        await locked.refresh()
        #expect(locked.summary == .needsAttention)
    }

    @Test func showsOnlyNearbyPhonesThatAreNotConnected() async throws {
        let pixel = NearbyDevice(serviceName: "adb-A1-x", address: try DeviceAddress("192.168.1.20:5555"))
        let other = NearbyDevice(serviceName: "adb-B2-y", address: try DeviceAddress("192.168.1.30:5555"))

        let connected = model(Fake(found: .success([phone(.connected)]), nearby: [pixel, other]))
        await connected.refresh()
        await connected.watchNearbyDevices()
        #expect(connected.nearby == [other])
        #expect(connected.summary == .connected(1))

        let waiting = model(Fake(nearby: [pixel]))
        await waiting.watchNearbyDevices()
        await waiting.updateInBackground()
        #expect(waiting.phase == .loading, "Background updates wait for the first full refresh")
        #expect(waiting.nearby.isEmpty)
        await waiting.refresh()
        #expect(waiting.summary == .nearbyFound)

        let blocked = model(Fake(blocked: true))
        await blocked.watchNearbyDevices()
        #expect(blocked.isLocalNetworkBlocked)
    }

    @Test func failedNearbyConnectionSuggestsPairing() async throws {
        let pixel = NearbyDevice(serviceName: "adb-A1-x", address: try DeviceAddress("192.168.1.20:5555"))
        let subject = model(Fake(nearby: [pixel], connectError: ADBCommandError(output("refused", code: 1))))
        await subject.refresh()
        await subject.connect(pixel)
        #expect(subject.actionError?.contains("refused") == true)
        #expect(subject.actionError?.contains("pair") == true)
    }

    @Test func failedReconnectShowsAnError() async {
        let failure = ADBCommandError(output("no route", code: 1))
        let subject = model(Fake(found: .success([phone(.offline)]), connectError: failure))
        await subject.refresh()
        await subject.reconnect(phone(.offline))
        #expect(subject.actionError == "no route")
        #expect(subject.busySerials.isEmpty)
    }

    /// A phone that can be connected and disconnected.
    @MainActor
    private final class FakePhone: ADBLocating, DeviceDiscovering, NearbyDeviceFinding, DeviceConnecting {
        let nearby: NearbyDevice
        var isConnected = false
        var connections = 0
        init(_ nearby: NearbyDevice) { self.nearby = nearby }

        func locate(customPath: String?) async throws -> ADBInstallation { adb }
        func devices(using adb: ADBInstallation) async throws -> [AndroidDevice] {
            isConnected ? [AndroidDevice(serial: nearby.address.description, state: .connected)] : []
        }
        func updates() -> AsyncStream<NearbyUpdate> {
            AsyncStream { $0.yield(.found([nearby])); $0.finish() }
        }
        func connect(to address: DeviceAddress, using adb: ADBInstallation) async throws {
            isConnected = true
            connections += 1
        }
        func disconnect(serial: String, using adb: ADBInstallation) async throws { isConnected = false }
    }

    @Test func reconnectsKnownPhonesUntilDisconnectedByHand() async throws {
        let suite = "DroidLinkTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let phone = FakePhone(NearbyDevice(serviceName: "adb-A1-x", address: try DeviceAddress("192.168.1.20:5555")))
        func makeModel() -> DevicesViewModel {
            DevicesViewModel(
                locator: phone, discovery: phone, nearbyFinder: phone, connection: phone,
                customADBPath: { nil }, reconnects: { true }, defaults: defaults)
        }

        let first = makeModel()
        await first.refresh()
        await first.watchNearbyDevices()
        #expect(phone.connections == 0, "An unknown phone is never connected without asking")
        await first.connect(phone.nearby)
        await first.updateInBackground()
        #expect(phone.connections == 1)

        phone.isConnected = false
        let second = makeModel()
        await second.refresh()
        await second.watchNearbyDevices()
        #expect(phone.connections == 2, "A known phone is connected again, also after a restart")
        #expect(second.connectedSerials == ["192.168.1.20:5555"])

        await second.disconnect(try #require(second.devices.first))
        await second.updateInBackground()
        #expect(phone.connections == 2, "Disconnecting by hand is respected")
    }
}
