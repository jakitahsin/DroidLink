# Pixel 3 feature test

28 December 2026. Google Pixel 3, Android 12, over Wi-Fi, with the Ridmik keyboard.

With the final code, 63 of the 64 automatic tests ran on the phone and passed. The remaining one only draws pictures of DroidLink's windows; it last passed on the emulator, before the leftover-file fix below.

**Open problem:** the phone stopped accepting connections twice, although it stayed on the Wi-Fi network. It behaved as if Wireless debugging had been turned off. The cause is not known. One possibility is the phone moving between access points of the same network: Android allows Wireless debugging for each access point separately.

| Feature | Result on the Pixel 3 |
|---|---|
| Automatic discovery and one-click Connect | Works in the app |
| Live picture | Works in the app; first picture after 1.3–2.1 s |
| Smoothness while scrolling | About 16–22 frames per second at low quality (one short measurement) |
| Home, Back and Screenshot buttons, swipe to scroll | Work in the app window |
| Closing the window | Nothing left running; a small file can remain, see below |
| Tap, drag, typing, Bangla | Pass |
| Paste from the Mac | Passes |
| Select all and copy to the Mac | Failed at first; fixed and passed with Ridmik |
| Copy with the phone's own Copy button | Reaches the Mac |
| Sound | Sound data arrives; not yet listened to through the speakers |
| Files both ways, screenshot | Pass |
| Rotation, reading notifications | Pass |
| Reconnecting | About 2 s when the server stops. When the phone itself stops accepting connections, the window says so and keeps trying |
| Screen off while mirroring | Works; the picture continues |

Not tested on the phone: pinch, drag and drop of files, cut, the App Switcher, Mute and Files buttons in the window, locking the phone at the end, and notifications appearing on the Mac.

## Problems found
- **Select all did nothing.** Ridmik keeps Ctrl+A for itself. DroidLink now moves to the start of the text and selects to the end.
- **Shift + arrow keys did not select.** Android must see the Shift key itself go down, so DroidLink now sends it.
- **Copy did nothing after selecting backwards.** Android refuses to copy when the cursor is at the very start of the text. Selecting forwards avoids this.
- **A 0.7 MB helper file could stay on the phone** after a lost connection. DroidLink now removes files older than an hour the next time it starts mirroring.

The phone is now also kept awake while it is being mirrored, not only while it is charging. This uses more battery.
