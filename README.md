# DroidLink

Android-to-macOS wireless screen mirroring and device control.

| Folder | Purpose |
|---|---|
| `macOS/` | Native macOS app (Swift) |
| `Android/` | Future companion app (Kotlin) |
| `Engine/` | Mirroring and control engine |
| `Documentation/` | Project documents, including the environment setup report |
| `Resources/` | Icons, images and other assets |
| `Scripts/` | Helper scripts |

## Features
- Finds phones on Wi-Fi and connects with one click; reconnects known phones automatically
- Live screen, with rotation
- Mouse, trackpad and keyboard control, including Bangla and emoji
- The phone's sound on the Mac
- Copy and paste in both directions
- File transfer in both directions, and screenshots
- Phone notifications and incoming calls on the Mac (off until you turn it on)

See `Documentation/USER_GUIDE.md` for how to use it and `Documentation/ARCHITECTURE.md` for how it works.

## Third-party software
DroidLink includes the server from [scrcpy](https://github.com/Genymobile/scrcpy) 5.2, licensed under Apache 2.0.
The license is in `macOS/DroidLink/Resources/scrcpy-LICENSE.txt`.
