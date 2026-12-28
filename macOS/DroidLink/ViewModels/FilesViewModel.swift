import Foundation
import Observation

/// Copies files between the Mac and one phone.
@MainActor
@Observable
final class FilesViewModel {
    var folder = PhoneFolder.downloads
    private(set) var files: [String] = []
    private(set) var isLoading = false
    /// Describes the copy in progress, for example "Sending 1 of 3".
    private(set) var progress: String?
    private(set) var result: String?
    var error: String?

    @ObservationIgnored private let service: any FileTransferring
    @ObservationIgnored private let adb: @MainActor () -> ADBInstallation?
    @ObservationIgnored private let macFolder: URL

    init(
        service: any FileTransferring,
        adb: @escaping @MainActor () -> ADBInstallation?,
        macFolder: URL = .downloadsDirectory
    ) {
        self.service = service
        self.adb = adb
        self.macFolder = macFolder
    }

    func load(from serial: String) async {
        guard let adb = adb() else { return }
        let requested = folder
        isLoading = true
        do {
            let found = try await service.files(in: requested, serial: serial, using: adb)
            guard requested == folder else { return }
            files = found
        } catch {
            guard requested == folder, !Task.isCancelled else { return }
            files = []
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    /// Returns the paths of the new files on the phone.
    @discardableResult
    func send(_ urls: [URL], to serial: String) async -> [String] {
        await copy(urls, verb: "Sending", done: "in the phone's Downloads") { adb, url in
            guard !url.hasDirectoryPath else { throw FolderError() }
            return try await self.service.send(url, serial: serial, using: adb)
        }
    }

    @discardableResult
    func receive(_ names: [String], from serial: String) async -> [URL] {
        let folder = folder
        return await copy(names, verb: "Saving", done: "in this Mac's Downloads") { adb, name in
            try await self.service.receive(name, from: folder, to: self.macFolder, serial: serial, using: adb)
        }
    }

    func screenshot(of serial: String) async -> URL? {
        guard let adb = adb() else { return nil }
        do {
            return try await service.screenshot(to: macFolder, serial: serial, using: adb)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    private func copy<Item: Sendable, Output: Sendable>(
        _ items: [Item], verb: String, done: String,
        _ action: @MainActor (ADBInstallation, Item) async throws -> Output
    ) async -> [Output] {
        guard let adb = adb(), progress == nil, !items.isEmpty else { return [] }
        defer { progress = nil }
        result = nil
        var outputs: [Output] = []
        for (index, item) in items.enumerated() {
            progress = items.count == 1 ? "\(verb)…" : "\(verb) \(index + 1) of \(items.count)…"
            do {
                outputs.append(try await action(adb, item))
            } catch {
                self.error = error.localizedDescription
                break
            }
        }
        if !outputs.isEmpty {
            result = "\(outputs.count == 1 ? "1 file is" : "\(outputs.count) files are") \(done)"
        }
        return outputs
    }

    struct FolderError: LocalizedError {
        var errorDescription: String? { "Folders cannot be sent. Choose the files inside, or compress the folder first." }
    }
}
