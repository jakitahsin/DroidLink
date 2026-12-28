# DroidLink for macOS: architecture

Milestone 1: app foundation and ADB device discovery. Screen mirroring is not included.

Open `macOS/DroidLink.xcodeproj` in Xcode. Press ⌘R to run and ⌘U to test.
Requires macOS 15 or later on Apple silicon. There are no third-party dependencies.

## Layers
Views → ViewModels → Services / Connection → ProcessRunner → `adb`

| Folder | Responsibility |
|---|---|
| `App` | Starts the app, creates the services, defines the menus |
| `Views` | Draws state and forwards actions |
| `ViewModels` | Screen state, on the main actor |
| `Models` | Plain data types |
| `Services` | Finds ADB (`ADBLocator`), lists devices (`DeviceDiscoveryService`) and finds phones on Wi-Fi (`NearbyDeviceBrowser`) |
| `Connection` | Validates addresses; runs `adb connect` and `adb disconnect` |
| `Utilities` | Starts processes and parses ADB output |

## Decisions
- **No shell.** `ProcessRunner` passes an executable and separate arguments. Addresses are validated first and cannot begin with `-`.
- **Output goes to temporary files, not pipes.** ADB can leave a background server holding a pipe open, which would make the app wait forever.
- **Every command has a time limit** and stops when its task is cancelled.
- **App Sandbox is off.** A sandboxed app cannot use the user's own ADB. Hardened Runtime is on. This rules out the Mac App Store unless the design changes.
- **ADB is found by checking known folders.** Apps opened from Finder do not receive the Terminal's PATH.
- **Phones on Wi-Fi are found with Bonjour, not `adb mdns services`.** In testing, ADB's list stayed empty while Bonjour saw the phone. The service type is declared in `macOS/Info.plist`, as macOS requires.
- **The device list updates every 5 seconds.** Full refreshes take priority, and out-of-date background answers are discarded.
- **A custom ADB path is never silently replaced.** If it stops working, the app says so.
- **`adb connect` output is checked.** ADB can exit with 0 even when the connection fails.

## Current limits
- Pairing is done in Terminal: see `PIXEL3_CONNECTION_TEST.md`.
- A phone found on Wi-Fi shows its serial number until it connects, because its model is not announced.
- One phone can appear twice if ADB lists it by both address and service name.
- Builds are signed for this Mac only.
