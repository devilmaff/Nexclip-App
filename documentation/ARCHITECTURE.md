# NEXCLIP Architecture Documentation

## High-Level Design

NEXCLIP uses a local-first peer architecture with **Windows** acting as the WebSocket host and **Android** acting as a persistent WebSocket client over local Wi-Fi.

```text
+-----------------------------------+          Local Wi-Fi (TCP/WebSocket)          +-----------------------------------+
|          Windows Desktop          | <===========================================> |            Android App            |
|                                   |     ws://<ip>:48755/ws (or wss:// TLS)       |                                   |
| - NexclipWsServer                 |                                               | - NexclipWsClient (auto-reconnect)|
| - LanDiscoveryBroadcaster (UDP)   | <---- UDP Beacon (Port 48756, non-secret) --- | - LanDiscoveryListener            |
| - Win32 FFI Clipboard Monitor     |                                               | - Kotlin ClipboardManager Bridge  |
| - Shell_NotifyIconW System Tray   |                                               | - MobileScanner QR Pairing        |
| - sqflite_common_ffi (SQLite)     |                                               | - sqflite (SQLite)                |
+-----------------------------------+                                               +-----------------------------------+
                 |                                                                                   |
                 +-----------------------------> shared_core (nexclip_core) <------------------------+
                   SyncMessage, PairingPayload, ClipboardSyncGuard, SecurityService, NexclipSyncController
```

## Wire Protocol (`SyncMessage`)

All WebSocket frames are UTF-8 JSON objects matching:

```json
{
  "id": "unique-message-id",
  "type": "clipboard",
  "deviceId": "device-001",
  "content": "Hello NEXCLIP",
  "timestamp": "2026-12-24T08:00:00.000Z",
  "protocolVersion": 1,
  "deviceName": "Pixel 9",
  "platform": "android",
  "contentHash": "<sha256-hex>"
}
```

### Handshake & Authentication Flow
1. Client connects to `ws://<host>:<port>/ws` (or `wss://` when TLS PEM cert/key is configured).
2. Server starts a 6-second authentication timer.
3. Client sends `type: "auth"` with `deviceId`, `deviceName`, `platform`, and `token`.
4. Server checks `_revokedDeviceIds`, performs constant-time verification against either the active pairing token or an existing non-revoked paired device record, and responds with `auth_ok` or `auth_error` (followed by closing socket with code `4001`).
5. Authenticated sessions maintain keepalive using `ping` / `pong` every 15 seconds.

## Loop & Duplicate Prevention (`ClipboardSyncGuard`)

1. **Duplicate Message Prevention:** Every processed `SyncMessage.id` is recorded in a bounded LRU queue/set (`maxTrackedMessageIds = 500`). Re-delivered frames with the same ID are dropped immediately.
2. **Echo Loop Prevention:** Before writing incoming remote text to the local OS clipboard, `recordRemoteWrite(content)` stores `sha256(content)` and the UTC timestamp. When the local OS clipboard listener fires within the suppression window (default `3s`), `shouldBroadcastLocalChange(content)` detects the matching hash and suppresses re-broadcasting.
3. **Multi-Device Relay:** When one Android phone sends a clipboard item to Windows, the server writes it to Windows clipboard AND relays it to all *other* connected Android devices (`excludeDeviceId: senderId`).

## Platform Clipboard Integration & Single-Instance Behavior

- **Windows (`windows_app`):**
  - Polls `GetClipboardSequenceNumber()` every `300ms` via `package:win32` without opening/locking the clipboard unless the sequence number changes.
  - Reads and writes `CF_UNICODETEXT` UTF-16 memory (`OpenClipboard`, `GetClipboardData`, `SetClipboardData`).
  - Enforces a single host instance via `Local\NEXCLIP_SingleInstance_Mutex` in `main.cpp`, restoring/focusing the existing tray window if launched again.
- **Android (`android_app`):**
  - Uses Kotlin `android.content.ClipboardManager` via MethodChannel (`com.nexclip/clipboard`).
  - Respects Android 10+ background clipboard restrictions: automatic reading runs only while the Activity has window focus (`hasWindowFocus()` / `AppLifecycleState.resumed`). Manual `Copy & Send` works immediately whenever the user opens the app.

## Streaming File Transfer (Up to 2 GB)

- **Server Endpoints (`NexclipWsServer`):**
  - `POST /files/upload`: Authenticates `X-Nexclip-Token` + `X-Nexclip-Device-Id`, checks `Content-Length <= 2 GiB`, sanitizes file names, and streams chunks directly to `Downloads\NEXCLIP\<filename>.part` before atomic rename.
  - `GET /files/download/<transferId>`: Authenticates per-transfer or pairing token and streams file bytes (`bufferOutput = false`) directly to the Android client into `NEXCLIP_Files`.
- **Signaling:** Windows hosts announce outgoing files via `SyncMessageType.futureTransfer` (`action: "file_offer"`), triggering streaming download on connected Android peers.
