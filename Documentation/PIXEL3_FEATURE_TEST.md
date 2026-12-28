# Pixel 3 feature test

28 December 2026. Google Pixel 3, Android 12, over Wi-Fi, with the Ridmik keyboard.

The phone went offline during the last test run and then refused connections, so the final code has not been fully tested on it. The same code passes all 64 tests on the Android 12 emulator.

| Feature | Result on the Pixel 3 |
|---|---|
| Automatic discovery and one-click Connect | Works in the app |
| Live picture | Works in the app; first picture after about 1.9 s |
| Smoothness while scrolling | About 16–22 frames per second at low quality (one short measurement) |
| Home button, swipe to scroll | Work in the app window |
| Closing the window | Nothing left running or stored on the phone |
| Tap, drag, typing, Bangla | Pass |
| Paste from the Mac | Passes |
| Select all | Failed, fixed, not repeated with the final version |
| ⌘C and ⌘X with Ridmik | Failed; the cause found is fixed, not repeated on the phone |
| Copy with the phone's own Copy button | Reaches the Mac |
| Sound | Sound data arrives; not yet listened to through the speakers |
| Files both ways, screenshot | Pass |
| Rotation, reading notifications | Passed in the first run; failed in the last run, when the phone dropped off |
| Reconnecting | 2.1 s in the first run; failed in the last run, when the phone dropped off |
| Screen off while mirroring | Works; the picture continues |

Not tested on the phone: pinch, drag and drop of files, the Back, App Switcher, Mute, Screenshot and Files buttons in the window, locking the phone at the end, and notifications appearing on the Mac.

## Problems found
- **Select all did nothing.** Ridmik keeps Ctrl+A for itself. DroidLink now moves to the start of the text and selects to the end.
- **Shift + arrow keys did not select.** Android must see the Shift key itself go down, so DroidLink now sends it.
- **Copy did nothing after selecting backwards.** Android refuses to copy when the cursor is at the very start of the text. Selecting forwards avoids this.

The phone is now also kept awake while it is being mirrored, not only while it is charging. This uses more battery.
