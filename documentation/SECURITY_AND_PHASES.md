# Security, Privacy, and Development Phases

## Security & Privacy Architecture

1. **Zero Cloud Storage:** Clipboard text never leaves your local Wi-Fi network.
2. **Token Authentication:** Every WebSocket connection must authenticate with a high-entropy 32-character pairing token (`SecurityService.generatePairingToken`) using constant-time comparison (`constantTimeEquals`). Unauthenticated sockets are disconnected after 6 seconds.
3. **Optional TLS (`wss://`):** Windows supports `HttpServer.bindSecure` using local PEM certificate/key files (`TlsConfig`), and Android validates pinned SHA-256 certificate fingerprints when configured.
4. **Device Revocation:** Windows hosts can immediately disconnect and permanently revoke any paired Android device (`revokeDevice`), closing its WebSocket and rejecting future reconnects.
5. **Sensitive Content Safeguards:** `SecurityService.isLikelySensitive` flags private key headers, `password=`/`api_key=` assignments, JWTs, known token prefixes (`ghp_`, `sk-`, `AKIA`, `xox*`), Luhn-valid card numbers, and high-complexity single-line passwords. When enabled (default), automatic sync skips these items and history masks them until explicitly revealed.
6. **History Controls:** Users can disable clipboard history persistence entirely, set maximum retention (`50–500` items), delete individual entries, or clear all history.

## Development Phases

- **Phase 1 (Implemented & Tested):** Monorepo structure, dark Material 3 UI for Android & Windows, authenticated local Wi-Fi WebSocket server/client, manual text send/receive in both directions.
- **Phase 2 (Implemented & Tested):** Automatic Windows Win32 `GetClipboardSequenceNumber` + `CF_UNICODETEXT` monitoring, Android `ClipboardManager` foreground bridge respecting OS restrictions, `ClipboardSyncGuard` loop & duplicate prevention.
- **Phase 3 (Implemented & Tested):** QR code pairing (`qr_flutter` + `mobile_scanner`), UDP LAN discovery, SQLite persistence (`sqflite` + `sqflite_common_ffi`), automatic reconnection, device revocation, Windows system tray & `HKCU` startup option.
- **Phase 4 (Partially Implemented + Protocol Groundwork):** Streaming file transfer up to `2 GiB` (`POST /files/upload`, `GET /files/download/<id>`, `NexclipFileTransferClient`) is implemented and tested on both Windows and Android. `NexclipTransport` contracts remain in `shared_core` while Bluetooth Low Energy backup transport remains intentionally marked as a Phase 4 placeholder in UI settings (no fake BLE implementation).
- **Phase 5 (Builds & Packaging):** Android release APK built (`android_app/build/app/outputs/flutter-apk/app-release.apk`), Windows release executable built (`windows_app/build/windows/x64/runner/Release/nexclip.exe`), and Inno Setup installer script ready (`installers/nexclip_windows_setup.iss`).
