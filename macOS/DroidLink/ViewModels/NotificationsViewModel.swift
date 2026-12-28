import Foundation
import Observation

/// Copies new phone notifications to the Mac while the setting is on.
@MainActor
@Observable
final class NotificationsViewModel {
    /// True when macOS refused permission to show notifications.
    private(set) var isBlocked = false

    @ObservationIgnored private let reader: any PhoneNotificationReading
    @ObservationIgnored private let center: any NotificationShowing
    @ObservationIgnored private let callPanel: any CallShowing
    @ObservationIgnored private var calls: [String: [IncomingCall]] = [:]
    @ObservationIgnored private var ignored: Set<String> = []
    @ObservationIgnored private var states: [String: IncomingCall.State] = [:]
    @ObservationIgnored private let responder: any CallResponding
    @ObservationIgnored private var adb: ADBInstallation?
    @ObservationIgnored private var known: [String: Set<PhoneNotification>] = [:]

    init(reader: any PhoneNotificationReading, center: any NotificationShowing, calls: any CallShowing, responder: any CallResponding) {
        self.reader = reader
        self.center = center
        callPanel = calls
        self.responder = responder
    }

    func start() async {
        known = [:]
        isBlocked = await !center.requestPermission()
    }

    /// Copies notifications and calls until the surrounding task is cancelled.
    func watch(_ serials: [String], using adb: ADBInstallation) async {
        known = known.filter { serials.contains($0.key) }
        guard !serials.isEmpty else { return }
        // Without this, macOS slows the app down in the background and calls arrive late.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Showing a phone's notifications")
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            // Nobody would notice the end of a call any more.
            calls = [:]
            showCalls()
        }
        await withTaskGroup(of: Void.self) { group in
            for serial in serials {
                group.addTask { await self.watch(serial, using: adb) }
            }
        }
    }

    private func watch(_ serial: String, using adb: ADBInstallation) async {
        while !Task.isCancelled {
            await check(serial, using: adb)
            // Some apps update a notification many times in a row.
            try? await Task.sleep(for: .milliseconds(500))
            do {
                try await reader.waitForChange(on: serial, using: adb)
            } catch {
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func check(_ serial: String, using adb: ADBInstallation) async {
        guard let current = try? await reader.notifications(of: serial, using: adb), !Task.isCancelled else { return }
        self.adb = adb
        // A call matters even at the first look, because it is ringing now.
        calls[serial] = current.filter(\.isIncomingCall).map { IncomingCall(serial: serial, notification: $0) }
        showCalls()

        let messages = current.filter { !$0.isIncomingCall }
        // The first look only records what is already there, so old notifications do not all appear at once.
        if let known = known[serial] {
            for notification in messages where !known.contains(notification) {
                center.show(notification, from: serial)
            }
        }
        known[serial] = Set(messages)
    }

    /// Hides a call on the Mac. The phone keeps ringing.
    func ignore(_ call: IncomingCall) {
        ignored.insert(call.id)
        showCalls()
    }

    /// Answers or declines a call. The card stays until the phone reports that it stopped ringing.
    func respond(_ action: CallAction, to call: IncomingCall, patience: Duration = .seconds(4)) async {
        guard let adb, states[call.id] != .answering, states[call.id] != .declining else { return }
        states[call.id] = action == .answer ? .answering : .declining
        showCalls()
        if (try? await responder.respond(action, to: call.notification, on: call.serial, using: adb)) != nil {
            try? await Task.sleep(for: patience)
        }
        // Still there, so the phone did not do it. An ended call has no state any more.
        guard states[call.id] != nil else { return }
        states[call.id] = .failed(action)
        showCalls()
    }

    private func showCalls() {
        let ringing = calls.keys.sorted().flatMap { calls[$0] ?? [] }
        // The next call from the same app can have the same identifier.
        ignored.formIntersection(ringing.map(\.id))
        states = states.filter { state in ringing.contains { $0.id == state.key } }
        callPanel.show(ringing.filter { !ignored.contains($0.id) }.map { call in
            var call = call
            call.state = states[call.id] ?? .ringing
            return call
        })
    }
}
