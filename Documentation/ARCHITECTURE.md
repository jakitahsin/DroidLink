# DroidLink for macOS: architecture

A native SwiftUI app that finds, mirrors and controls Android phones.

Open `macOS/DroidLink.xcodeproj` in Xcode. Press ⌘R to run and ⌘U to test.
Requires macOS 15 or later on Apple silicon. The only third-party part is scrcpy's server, which runs on the phone.

## Layers
Views → ViewModels → Services / Connection / Mirroring → ProcessRunner → `adb`

| Folder | Responsibility |
|---|---|
| `App` | Starts the app, creates the services, defines the menus |
| `Views` | Draws state and forwards actions |
| `ViewModels` | Screen state, on the main actor |
| `Models` | Plain data types |
| `Services` | Finds ADB and phones, copies files, reads notifications, recognises a phone after it reconnects |
| `Connection` | Connects phones; starts scrcpy's server (`ScrcpyServer`) and talks to it (`SocketStream`) |
| `Mirroring` | One mirroring session: video, sound and control messages |
| `Resources` | The bundled server and its license |
| `Utilities` | Starts processes and parses ADB output |

## How mirroring works
1. `adb push` copies the server to the phone. `adb forward` opens a tunnel that listens on this Mac only.
2. `adb shell` starts the server. DroidLink opens three streams in a fixed order: video, sound, control.
3. The tunnel is removed at once. Open streams keep working, so no tunnel can be left behind.
4. `H264SampleBuilder` prepares each frame, and Apple's `AVSampleBufferVideoRenderer` decodes and shows it.
5. Mouse and keyboard input is encoded by `ControlMessage` and sent back.
6. Closing the window closes the streams. The server then stops and deletes its own file.

No root access is needed, and no app is installed on the phone.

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

- **The server version is fixed at 5.2.** scrcpy can change its protocol in any release. To upgrade, replace the file, change `ScrcpyServer.version`, compare the protocol, and run the live tests.
- **Every session has its own server file on the phone,** because an ending session deletes its file while the next one may be starting.
- **Sound is sent uncompressed** (about 1.5 Mbit/s). This avoids decoding delay. Sound that would lag by more than 0.2 seconds is dropped.
- **Text outside the basic keyboard is pasted.** Android can only type characters on its built-in keyboard, so Bangla and emoji go through the phone's clipboard.
- **The clipboard echo is ignored.** scrcpy can report text back that DroidLink just sent, which would replace the Mac's clipboard.
- **The clipboard works without mirroring.** For each connected phone, `ClipboardViewModel` runs the same server without picture and sound. It pauses while a window mirrors that phone, because only the mirroring connection can recognise the echo.
- **File names never reach the phone's shell.** `adb push` and `adb pull` send them as data, and only fixed folders can be listed. Existing files are never replaced.
- **Notifications are read when Android's event log reports a change,** and at least every 15 seconds. Android marks both ringing and answered calls as ongoing, so a ringing call is recognised by its Answer button, or by its request for the whole screen. Silent and ongoing ones are skipped.
- **DroidLink restarts ADB's background server when it is cut off.** macOS lets the server use the local network only through the app that started it. When that app is gone, every connection fails with "No route to host". DroidLink then restarts the server, at most once a minute and never while a device is connected. It also does this before pairing.
- **Pairing uses Android's own QR format.** The code holds a random name and a one-time password. The phone announces that name with Bonjour, and `adb pair` does the rest. A phone can stop announcing itself, so a six-digit code with a typed address works as well.
- **Each phone's last address is remembered.** When Bonjour does not show a remembered phone, DroidLink tries that address every 15 seconds. ADB can also list one phone twice, by address and by name, so entries with the same serial number are shown once.
- **Calls are answered in two ways.** For the phone's own calls, ADB sends Android's call keys, and only while a call is ringing. Android does not let other programs answer WhatsApp or Messenger calls, so a small helper (`Android/CallButton`) presses the button in the call's notification through Android's UI automation. It runs with ADB's rights for a few seconds and is not installed. On a locked phone it looks for the button on the app's own call screen. After changing it, run `Scripts/build-call-button.sh`.
- **Only phones the user connected before are reconnected.** Disconnecting by hand forgets a phone.

## Tests
⌘U runs the normal tests. Live tests need a phone or emulator:

```
TEST_RUNNER_DROIDLINK_TEST_DEVICE=<serial> xcodebuild -project macOS/DroidLink.xcodeproj -scheme DroidLink test
```

They open Settings, rotate the screen, play a ringtone and post a test notification. `TEST_RUNNER_DROIDLINK_ENDURANCE=600` adds a 10-minute run, and `TEST_RUNNER_DROIDLINK_PICTURES=<folder>` saves pictures of the windows.

## Current limits
- Apps that block screenshots, such as banking apps, appear black. Android enforces this, and DroidLink does not bypass it.
- Sound needs Android 11 or later.
- Automatic reconnection and notifications need the main DroidLink window to stay open.
- Notifications cannot be answered or dismissed from the Mac, and app names are taken from package names.
- App files (`.apk`) are copied, not installed.
- A phone found on Wi-Fi shows its serial number until it connects, because its model is not announced.
- One phone can appear twice if ADB lists it by both address and service name.
- Builds are signed for this Mac only.
