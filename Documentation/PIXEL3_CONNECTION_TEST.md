# Pixel 3 wireless connection test

Goal: MacBook → wireless ADB → Google Pixel 3 (Android 12) → scrcpy

Status: passed on 2026-12-28.

| Check | Result |
|---|---|
| Phone | Pixel 3, Android 12 (API 31) |
| Wireless ADB | Connected, encrypted |
| DroidLink: refresh, disconnect, connect | Passed |
| scrcpy over Wi-Fi, 15 seconds | 1080x2160, hardware decoding, up to about 60 fps |

Pairing with a code did not succeed and was not needed: this Mac had already been approved through "Allow USB debugging". Touch control and sound were not checked.

## Before you start
- Use a private home or office Wi-Fi network, never public Wi-Fi.
- Put the Mac and the phone on the same network. Guest networks often block device-to-device traffic.

## On the phone
1. Settings → About phone → tap **Build number** seven times.
2. Settings → System → Developer options → turn on **Wireless debugging** and allow it for this network.
3. Open **Wireless debugging** → **Pair device with pairing code**. Keep this screen open.

## On the Mac
1. Pair, using the address, port and code from the pairing screen. ADB asks for the code:
   `adb pair PHONE_IP:PAIRING_PORT`
2. Connect, using the address and port on the main Wireless debugging screen. This port differs from the pairing port:
   `adb connect PHONE_IP:CONNECT_PORT`
3. Check that the phone is listed as `device`:
   `adb devices -l`
4. Start mirroring:
   `scrcpy`

If macOS asks for local network access, it is needed to reach the phone over Wi-Fi.

## When finished
1. `adb disconnect`
2. Turn off **Wireless debugging** on the phone.

## If it fails
The connection port changes when Wireless debugging is turned off and on. To see the current address, run `adb mdns services`.

| Symptom | Try |
|---|---|
| Pairing fails | Reopen the pairing screen; the code and port change each time |
| Connection refused | Use the port on the main Wireless debugging screen |
| No route or timeout | Check both are on the same Wi-Fi, VPN is off, and local network access is allowed |
| `offline` | `adb disconnect`, toggle Wireless debugging, connect again |
| Stuttering picture | `scrcpy --max-size=1024 --video-bit-rate=4M` |

Do not forward ADB ports on your router.
