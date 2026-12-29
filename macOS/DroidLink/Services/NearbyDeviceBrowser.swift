import Foundation
import Network

enum NearbyUpdate: Equatable, Sendable {
    case found([NearbyDevice])
    /// macOS has not allowed the app to use the local network.
    case blocked
}

@MainActor
protocol NearbyDeviceFinding {
    func updates() -> AsyncStream<NearbyUpdate>
    /// Finds a phone's address again. It changes whenever Wireless debugging is turned on.
    func lookAgain(for serviceName: String)
}

/// Finds phones with Bonjour, the discovery system built into macOS.
///
/// ADB has its own `adb mdns services` command, but in testing it regularly missed a phone
/// that Bonjour could see.
@MainActor
final class NearbyDeviceBrowser: NearbyDeviceFinding {
    private static let serviceType = "_adb-tls-connect._tcp"

    private var browser: NWBrowser?
    private var continuation: AsyncStream<NearbyUpdate>.Continuation?
    private var visible: [String: NWEndpoint] = [:]
    private var lookups: [String: NWConnection] = [:]
    private var phones: [String: NearbyDevice] = [:]

    func updates() -> AsyncStream<NearbyUpdate> {
        stop()
        let (stream, continuation) = AsyncStream.makeStream(of: NearbyUpdate.self)
        self.continuation = continuation

        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: NWParameters())
        // Every callback is delivered on the main queue, so the main actor can be assumed.
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.handle(results) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                if case .waiting(.dns(let code)) = state, code == kDNSServiceErr_PolicyDenied {
                    self?.continuation?.yield(.blocked)
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        return stream
    }

    /// macOS can keep showing a phone while its port changes, so the old address would stay in use.
    func lookAgain(for serviceName: String) {
        guard let endpoint = visible[serviceName], lookups[serviceName] == nil else { return }
        phones[serviceName] = nil
        publish()
        lookUpAddress(of: serviceName, at: endpoint)
    }

    private func stop() {
        browser?.cancel()
        lookups.values.forEach { $0.cancel() }
        continuation?.finish()
        (visible, lookups, phones) = ([:], [:], [:])
    }

    private func handle(_ results: Set<NWBrowser.Result>) {
        var current: [String: NWEndpoint] = [:]
        for result in results {
            if case .service(let name, _, _, _) = result.endpoint { current[name] = result.endpoint }
        }
        for name in visible.keys where current[name] == nil {
            lookups.removeValue(forKey: name)?.cancel()
            phones[name] = nil
        }
        let added = current.filter { visible[$0.key] == nil }
        visible = current
        publish()
        for (name, endpoint) in added { lookUpAddress(of: name, at: endpoint) }
    }

    /// Bonjour reports a name, but `adb connect` needs an address. Opening a connection makes
    /// macOS find the address, and also proves that the phone can be reached.
    private func lookUpAddress(of name: String, at endpoint: NWEndpoint) {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        lookups[name] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            MainActor.assumeIsolated {
                guard let self, let connection, self.lookups[name] === connection else { return }
                switch state {
                case .ready:
                    let address = Self.address(from: connection.currentPath?.remoteEndpoint)
                    self.finishLookup(name)
                    if let address {
                        self.phones[name] = NearbyDevice(serviceName: name, address: address)
                        self.publish()
                    }
                case .waiting, .failed:
                    self.finishLookup(name)
                    self.retryLookup(of: name)
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func finishLookup(_ name: String) {
        lookups.removeValue(forKey: name)?.cancel()
    }

    private func retryLookup(of name: String) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.lookups[name] == nil, self.phones[name] == nil,
                  let endpoint = self.visible[name] else { return }
            self.lookUpAddress(of: name, at: endpoint)
        }
    }

    private func publish() {
        continuation?.yield(.found(phones.values.sorted { $0.serviceName < $1.serviceName }))
    }

    nonisolated static func address(from endpoint: NWEndpoint?) -> DeviceAddress? {
        guard case .hostPort(.ipv4(let ip), let port) = endpoint else { return nil }
        // The text can end with a network interface, such as "192.168.1.20%en0".
        let host = "\(ip)".prefix { $0 != "%" }
        return try? DeviceAddress("\(host):\(port.rawValue)")
    }
}
