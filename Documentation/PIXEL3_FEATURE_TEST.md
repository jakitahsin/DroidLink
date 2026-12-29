# Pixel 3 feature test

28 December 2026. Google Pixel 3, Android 12, over Wi-Fi, with the Ridmik keyboard.

Before the reconnecting fix below, 63 of the 64 automatic tests ran on the phone and passed. The remaining one only draws pictures of DroidLink's windows; it last passed on the emulator, before the leftover-file fix below. After the reconnecting fix, all 57 tests that need no phone and the reconnecting test on the phone passed.

**Why the phone dropped off:** the phone's log says "Detected wifi network change. Disabling adbwifi." Android itself turns Wireless debugging off when the Wi-Fi connection changes, and DroidLink cannot turn it on again. Turn it on in Developer options; DroidLink then reconnects by itself.

| Feature | Result on the Pixel 3 |
|---|---|
| Automatic discovery and one-click Connect | Works in the app |
| Live picture | Works in the app; first picture after 1.3–2.1 s |
| Smoothness while scrolling | About 16–22 frames per second at low quality (one short measurement) |
| Home, Back and Screenshot buttons, swipe to scroll | Work in the app window |
| Closing the window | Nothing left running; a small file can remain, see below |
| Mute button | Its symbol changes; the silence was not listened to |
| Tap, drag, typing, Bangla | Pass |
| Paste from the Mac | Passes |
| Select all and copy to the Mac | Failed at first; fixed and passed with Ridmik |
| Copy with the phone's own Copy button | Reaches the Mac |
| Sound | Sound data arrives; not yet listened to through the speakers |
| Files both ways, screenshot | Pass |
| Cut | Passes |
| Pinch to zoom in and out | Works, tested with simulated trackpad events |
| App Switcher and Files buttons | Work in the app window |
| Locking the phone when mirroring ends | Works |
| Rotation, reading notifications | Pass |
| Reconnecting | About 2 s when the server stops. When the phone itself stops accepting connections, the window says so and keeps trying |
| Screen off while mirroring | Works; the picture continues |

Notifications appear on the Mac as banners. This was checked with the emulator, because the Pixel's Wireless debugging had turned off again; reading the Pixel's notifications passed separately.

Still to check: dropping a file on the window, a Pixel notification appearing on the Mac, and listening to the sound.

## Problems found
- **Select all did nothing.** Ridmik keeps Ctrl+A for itself. DroidLink now moves to the start of the text and selects to the end.
- **Shift + arrow keys did not select.** Android must see the Shift key itself go down, so DroidLink now sends it.
- **Copy did nothing after selecting backwards.** Android refuses to copy when the cursor is at the very start of the text. Selecting forwards avoids this.
- **A 0.7 MB helper file could stay on the phone** after a lost connection. DroidLink now removes files older than an hour the next time it starts mirroring.
- **The window gave up after about two minutes, and Try Again never worked** when the phone came back on a new port. The window now waits as long as the phone is away, and always looks up the new port. Tested with a simulated long absence on the phone, not yet by really turning Wireless debugging off and on.
- **Text copied on the phone only reached the Mac while mirroring.** It now arrives whenever the phone is connected, within 0.13 seconds: 12 of 12 simulated copies on the Pixel reached the Mac through the installed app. It cannot work while the phone is locked: Android then hides the clipboard.
- **The phone could no longer connect,** because ADB's background server had lost its access to the local network. DroidLink now restarts it; this was seen working on this Mac. DroidLink could also keep using an old port, and now looks it up again. The Pixel had also forgotten this Mac, and it did not announce itself on Wi-Fi or answer Bonjour questions, so scanning the QR code did nothing. Pairing with a six-digit code was added for this. On 29 December 2026 the Pixel was paired and connected again; which way of pairing was used was not noted. DroidLink then repaired ADB and reconnected by itself in 22 seconds after a restart of the app, using the remembered address.
- **Incoming calls were not shown,** because Android marks them as ongoing, like music. They now appear as a card. A real WhatsApp call showed the card in about a second. Messenger changes its notification half a second into a call, so a ringing call is recognised by its Answer button. The phone's owner then reported that calls appear on the Mac.
- **Answer and Decline on the card:** with a made-up call in Android's call style on the unlocked phone, the first version of the helper pressed both buttons in about a second, and Android's log showed each press. The phone's owner then tried the final version with real calls on 29 December 2026 and reported that everything works. The result for each app, and for the locked phone, was not noted separately.
- **macOS never asked for notification permission** when the app ran from a temporary folder. It asks when the app is in an Applications folder.

The phone is now also kept awake while it is being mirrored, not only while it is charging. This uses more battery.
