# DroidLink environment setup

Updated 2026-12-28. **All required software is installed. The Pixel 3 connects and mirrors over Wi-Fi.**

## Mac
MacBook Air M4 (Mac16,12), arm64, 16 GB RAM, about 100 GB free, macOS 27.2.1 (26B131), zsh.
System Integrity Protection and Gatekeeper are on. Neither was changed.

## Software
| Component | Version | Location | Tested |
|---|---|---|---|
| Command Line Tools | 27.3 | `/Library/Developer/CommandLineTools` | Yes |
| Swift | 6.4.4 | Xcode (also in Command Line Tools) | Compiled and ran a small program |
| Git | 2.54.0 (Apple Git-157) | `/usr/bin/git` | Repository created |
| Homebrew | 7.0.22 | `/opt/homebrew` | `brew doctor` clean |
| Android Studio | 2026.2.3.7 (Rabbit 3 Patch 1) | `/Applications/Android Studio.app` | Signature and files only; not opened yet |
| Java (bundled) | OpenJDK 25.0.4.1 | Inside Android Studio | Yes |
| Kotlin compiler (bundled) | 2.4.0 | Inside Android Studio | Compiled a class against both Android platforms |
| Android command-line tools | 24.0 | `cmdline-tools/latest` in the SDK | Yes |
| ADB / Platform Tools | 37.0.3 | `platform-tools` in the SDK | Connected to the Pixel 3 over Wi-Fi |
| Android build tools | 37.0.0 | `build-tools` in the SDK | `aapt2`, `d8`, `apksigner` run |
| Android platforms | API 31 (Android 12), API 37.2 | `platforms` in the SDK | Compiled against both |
| scrcpy | 5.2 | `/opt/homebrew/bin/scrcpy` | Mirrored the Pixel 3 over Wi-Fi at 1080x2160 |
| VS Code | 1.151.1 | `/Applications/Visual Studio Code.app` | Command works; not opened yet |
| Brave | 159.1.101.68 | `/Applications/Brave Browser.app` | Already installed |
| Xcode | 27.3 (27C47), macOS 27.3 SDK | `/Applications/Xcode.app` (Mac App Store) | Built, signed and ran a small Mac app |

Claude Code runs inside the Claude desktop app. There is no separate `claude` terminal command.

### VS Code extensions
- `swiftlang.swift-vscode` 2.18.1 (official Swift; formatting and debugging)
- `llvm-vs-code-extensions.lldb-dap` 0.4.1 (debugger, required by the Swift extension)
- `jetbrains.kotlin-server` 0.0.272 (official JetBrains Kotlin; early version)

Git support is built in.

## Configuration
- Active Apple tools: `/Applications/Xcode.app/Contents/Developer`
- Hardware decoding of H.264 and HEVC video is available on this Mac.
- Xcode license: accepted on this Mac by 2026-12-28.
- Android SDK: `~/Library/Android/sdk`
- `~/.zprofile` was created. It loads Homebrew, sets `ANDROID_HOME` and `JAVA_HOME`, and adds the SDK tools to PATH. Open a new Terminal window to use it.
- Git: branch `main`, no commits. Name and email are set for this repository only.
- Android SDK license: accepted by the owner on 2026-12-27.
- ADB's server listens on `127.0.0.1:5037` only.

## Remaining manual tasks
1. Open Android Studio once and complete its welcome screens. Choose the existing SDK if asked.

## Known limitations
- The Pixel 3's USB connection dropped repeatedly on 2026-12-28. The cause (cable, port or phone) is not known. Wi-Fi was stable during the test.
- Xcode's optional Metal Toolchain is not installed. It is needed only if DroidLink uses custom Metal graphics shaders: `xcodebuild -downloadComponent MetalToolchain`.
- Test builds are signed for this Mac only. Sharing the app with others will need an Apple Developer Program membership.
- Google has deprecated `sdkmanager`; it now forwards to the newer `android` command.
- Google's `android` command collects usage data by default. Add `--no-metrics` to turn that off for a command.
- No Android emulator is installed, because testing uses the Pixel 3.
- Android Studio and VS Code update themselves, so versions here may become outdated.
