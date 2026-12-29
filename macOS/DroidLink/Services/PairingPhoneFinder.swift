import Foundation
import Network

@MainActor
protocol PairingPhoneFinding {
    /// Waits until a phone has scanned the code, and returns where it can be paired.
    func address(of serviceName: String) async throws -> DeviceAddress
}

@MainActor
struct PairingPhoneFinder: PairingPhoneFinding {
    private static let serviceType = "_adb-tls-pairing._tcp"

    func address(of serviceName: String) async throws -> DeviceAddress {
        while true {
            try Task.checkCancellation()
            let endpoint = try await endpoint(of: serviceName)
            if let address = await resolve(endpoint) { return address }
            try await Task.sleep(for: .seconds(1))
        }
    }

    private func endpoint(of serviceName: String) async throws -> NWEndpoint {
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: NWParameters())
        let (stream, continuation) = AsyncStream.makeStream(of: NWEndpoint.self)
        browser.browseResultsChangedHandler = { results, _ in
            for result in results {
                if case .service(serviceName, _, _, _) = result.endpoint { continuation.yield(result.endpoint) }
            }
        }
        browser.start(queue: .main)
        defer { browser.cancel() }
        for await endpoint in stream { return endpoint }
        throw CancellationError()
    }

    /// Finds the address without contacting the phone: a UDP connection sends nothing by itself.
    /// The phone would treat a real connection as a failed attempt to pair.
    private func resolve(_ endpoint: NWEndpoint) async -> DeviceAddress? {
        let parameters = NWParameters.udp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        let connection = NWConnection(to: endpoint, using: parameters)
        let (stream, continuation) = AsyncStream.makeStream(of: DeviceAddress?.self)
        connection.stateUpdateHandler = { [weak connection] state in
            switch state {
            case .ready: continuation.yield(NearbyDeviceBrowser.address(from: connection?.currentPath?.remoteEndpoint))
            case .waiting, .failed: continuation.yield(nil)
            default: break
            }
        }
        connection.start(queue: .main)
        defer { connection.cancel() }
        for await address in stream { return address }
        return nil
    }
}
