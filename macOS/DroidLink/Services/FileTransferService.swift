import Foundation

/// The folders DroidLink can show. A fixed list means that no typed text ever becomes
/// part of a command on the phone.
enum PhoneFolder: String, CaseIterable, Identifiable, Sendable {
    case downloads = "Download"
    case camera = "DCIM/Camera"
    case pictures = "Pictures"
    case screenshots = "Pictures/Screenshots"
    case documents = "Documents"
    case movies = "Movies"
    case music = "Music"

    var id: Self { self }
    var path: String { "/sdcard/\(rawValue)/" }

    var title: String {
        switch self {
        case .downloads: "Downloads"
        case .camera: "Camera"
        case .pictures: "Pictures"
        case .screenshots: "Screenshots"
        case .documents: "Documents"
        case .movies: "Movies"
        case .music: "Music"
        }
    }
}

protocol FileTransferring: Sendable {
    /// File names, newest first.
    func files(in folder: PhoneFolder, serial: String, using adb: ADBInstallation) async throws -> [String]
    /// Copies a file to the phone's Downloads folder and returns its full path there.
    func send(_ file: URL, serial: String, using adb: ADBInstallation) async throws -> String
    /// Copies a file to a folder on the Mac and returns the new file.
    func receive(_ name: String, from folder: PhoneFolder, to destination: URL, serial: String, using adb: ADBInstallation) async throws -> URL
    func screenshot(to folder: URL, serial: String, using adb: ADBInstallation) async throws -> URL
}

struct FileTransferService: FileTransferring {
    let runner: any ProcessRunning
    private static let timeout = Duration.seconds(3600)

    func files(in folder: PhoneFolder, serial: String, using adb: ADBInstallation) async throws -> [String] {
        // -1 one per line, -p marks folders with "/", -t newest first.
        let output = try await runner.run(
            adb.executable, arguments: ["-s", serial, "shell", "ls", "-1pt", folder.path], timeout: .seconds(15))
        if output.exitCode != 0 {
            // A phone without this folder simply has no files in it.
            if output.standardError.contains("No such file") { return [] }
            throw ADBCommandError(output)
        }
        return output.standardOutput.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.hasSuffix("/") }
    }

    func send(_ file: URL, serial: String, using adb: ADBInstallation) async throws -> String {
        let folder = PhoneFolder.downloads
        let existing = Set(try await files(in: folder, serial: serial, using: adb).map { $0.lowercased() })
        let name = Self.freeName(for: file.lastPathComponent) { existing.contains($0.lowercased()) }
        // `adb push` and `adb pull` send names as data, so the phone's shell never sees them.
        let output = try await runner.run(
            adb.executable, arguments: ["-s", serial, "push", file.path(percentEncoded: false), folder.path + name],
            timeout: Self.timeout)
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
        return folder.path + name
    }

    func receive(_ name: String, from folder: PhoneFolder, to destination: URL, serial: String, using adb: ADBInstallation) async throws -> URL {
        let target = Self.freeFile(named: name, in: destination)
        let output = try await runner.run(
            adb.executable, arguments: ["-s", serial, "pull", folder.path + name, target.path(percentEncoded: false)],
            timeout: Self.timeout)
        guard output.exitCode == 0 else { throw ADBCommandError(output) }
        return target
    }

    func screenshot(to folder: URL, serial: String, using adb: ADBInstallation) async throws -> URL {
        let output = try await runner.run(
            adb.executable, arguments: ["-s", serial, "exec-out", "screencap", "-p"], timeout: .seconds(20))
        guard output.exitCode == 0, output.data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { throw ADBCommandError(output) }
        let time = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: .current))
        let file = Self.freeFile(named: "Phone Screenshot \(time).png", in: folder)
        try output.data.write(to: file, options: .withoutOverwriting)
        return file
    }

    private static func freeFile(named name: String, in folder: URL) -> URL {
        folder.appending(path: freeName(for: name) {
            FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
        })
    }

    /// Adds a number when the name is taken, so an existing file is never replaced.
    static func freeName(for name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let ending = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var number = 2
        while true {
            let candidate = ending.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ending)"
            if !isTaken(candidate) { return candidate }
            number += 1
        }
    }
}
