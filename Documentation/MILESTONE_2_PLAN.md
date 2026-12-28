# Milestone 2 plan: live screen mirroring

Status: approved and built 2026-12-28, together with the later milestones. Kept as a record; `ARCHITECTURE.md` describes the result.

## Goal
Click **Mirror Screen** on a connected phone and see its live screen in a DroidLink window.

Not included: mouse and keyboard control, sound, clipboard, automatic reconnection. Mirroring is view-only.

## Approach
DroidLink runs scrcpy's small server program on the phone and draws the video itself.

| Option | Result | Decision |
|---|---|---|
| A. Open the installed `scrcpy` program | Quick, but a separate window that DroidLink cannot style or extend | Rejected |
| B. Use scrcpy's server, draw natively | One native window and a base for control and sound | **Recommended** |
| C. Write our own phone server | Full control, but repeats years of scrcpy's work | Rejected |

## How it works
1. Copy `scrcpy-server` to the phone with `adb push`.
2. Open a private tunnel with `adb forward`. It listens on this Mac only.
3. Start the server with `adb shell`, with sound and control turned off.
4. Read the video packets from the tunnel.
5. Decode and show them with Apple's VideoToolbox and AVFoundation.
6. When the window closes, stop the server and remove the tunnel.

No root access is needed, and no app is installed on the phone.

## Checked on the Pixel 3
scrcpy documents its protocol for version 4.0 and says it can change between versions. A test with server 5.2 on 2026-12-28 matched the documented format:
dummy byte, device name, codec `h264`, session packet (640 x 1280), configuration packet, key frame, frames. First data arrived after 1.4 seconds.

## New files
| Folder | File | Job |
|---|---|---|
| Models | `MirroringState` | Starting, streaming, stopped, failed |
| Services | `MirroringService` | Runs one session from start to clean-up |
| Connection | `ScrcpyServer` | Copies and starts the server, manages the tunnel |
| Connection | `VideoStreamReader` | Reads packets from the tunnel |
| Utilities | `ScrcpyPacketParser` | Turns bytes into packets |
| Utilities | `H264SampleBuilder` | Prepares packets for Apple's decoder |
| ViewModels | `MirroringViewModel` | State for the mirror window |
| Views | `MirrorView`, `VideoLayerView` | The window and the video |

`ProcessRunner` also needs a way to run a program that keeps going, because the server runs for the whole session.

## Steps
1. Packet parser and H.264 preparation, with tests.
2. Server start, tunnel and clean-up.
3. First picture in a window.
4. Rotation, window size and aspect ratio.
5. Stopping, lost Wi-Fi and error messages.
6. Tests with the Pixel 3, then documentation.

## Done when
- The first picture appears within about 3 seconds.
- Motion looks smooth, and frame rate and delay are measured and recorded.
- Rotating the phone keeps the right shape.
- 10 minutes of mirroring shows no growing delay or memory use.
- Closing the window or losing Wi-Fi leaves no server or tunnel behind.

## Risks
| Risk | Response |
|---|---|
| Server and DroidLink must match versions exactly | Include server 5.2 in the app; upgrade on purpose only |
| Weak Wi-Fi causes delay | Limit size and bit rate; drop late frames |
| Some apps block screen capture | Android shows these as black. This is expected and will not be bypassed |

## Decision needed
Include `scrcpy-server` 5.2 (about 0.7 MB) inside DroidLink. It is Apache 2.0 licensed, so its license text must be included too. The alternative is using Homebrew's copy, which would break whenever Homebrew updates scrcpy.
