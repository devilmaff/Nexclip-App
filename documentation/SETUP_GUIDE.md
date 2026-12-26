# NEXCLIP Setup & Usage Guide

## 1. Prerequisites

- **Both devices** must be connected to the same local Wi-Fi network (or mobile hotspot).
- **Flutter SDK** `3.35.x` / Dart `3.9.x` (for building from source).
- **Android builds:** JDK 17 + Android SDK (platforms 34/35/36).
- **Windows desktop builds:** Visual Studio 2022 (or Build Tools) with **Desktop development with C++** and **Windows 10/11 SDK**.
- **Windows installer (optional):** Inno Setup 6 (`iscc.exe`).

## 2. Installing & Running

### Windows Host
1. Launch `nexclip.exe` (or run `flutter run -d windows` inside `windows_app/`).
2. On the Dashboard, verify **Server Listening** is green and note your **Local Wi-Fi IP** (e.g. `192.168.1.25`), **Port** (`48755`), and **QR Code**.
3. If prompted by Windows Defender Firewall, allow NEXCLIP on **Private networks**.

### Android Companion
1. Install `app-release.apk` (`android_app/build/app/outputs/flutter-apk/app-release.apk`).
2. Open **Devices** → tap **Scan QR Code** (grant Camera permission when prompted) and scan the QR code on your Windows Dashboard.
   - Alternatively, tap a host under **Discovered on Local Wi-Fi** or tap **Add Manually** and enter the IP, port, and pairing token.
3. Once the status badge shows **Connected**:
   - Copy text on Windows (`Ctrl + C`) → automatically syncs to Android clipboard & history.
   - Copy text on Android and open NEXCLIP (or tap **Copy & Send Current Clipboard**) → automatically updates Windows clipboard so you can press `Ctrl + V`.

## 3. Package Reference

- `nexclip_core` (`shared_core/`): Pure Dart shared protocol, WebSocket server/client, UDP discovery, loop guard, security helpers, SQLite schema.
- `provider`: Reactive state management in both apps.
- `sqflite` (Android) & `sqflite_common_ffi` + `sqlite3_flutter_libs` (Windows): Local SQLite clipboard history and paired device storage.
- `shared_preferences`: Local settings persistence.
- `mobile_scanner` + `permission_handler`: Android camera QR pairing.
- `qr_flutter`: Windows QR pairing code rendering.
- `flutter_local_notifications`: Android incoming clipboard alerts.
- `file_picker` & `open_filex`: Cross-platform file selection and opening received files on Android (up to 2 GB streaming).
- `win32` + `win32_registry`: Native Windows `CF_UNICODETEXT` clipboard monitoring and `HKCU\...\Run` startup registration.
