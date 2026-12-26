# NEXCLIP Network Troubleshooting Guide

## 1. Android Cannot Connect to Windows IP

- **Verify Same Wi-Fi Subnet:** Confirm both Windows (`ipconfig`) and Android Wi-Fi settings are on the same subnet (e.g., `192.168.1.x`). Guest Wi-Fi networks often enable **AP/Client Isolation**, which blocks device-to-device traffic on the same Wi-Fi.
- **Allow Port 48755 in Windows Firewall:**
  Run in an elevated PowerShell if Windows Firewall did not prompt automatically:
  ```powershell
  New-NetFirewallRule -DisplayName "NEXCLIP WebSocket" -Direction Inbound -Protocol TCP -LocalPort 48755 -Action Allow -Profile Private
  New-NetFirewallRule -DisplayName "NEXCLIP Discovery" -Direction Inbound -Protocol UDP -LocalPort 48756 -Action Allow -Profile Private
  ```
- **Check Windows Network Profile:** Ensure your Wi-Fi network in Windows Settings is marked **Private**, not **Public**.
- **VPN / Virtual Adapters:** If multiple adapters exist (Hyper-V, WSL, Docker, VMware), `NetworkUtils` prioritizes physical Wi-Fi (`192.168.x.x`), but you can check all interfaces with `ipconfig` and enter the Wi-Fi adapter's IPv4 manually on Android.

## 2. LAN Discovery Doesn't Show the Windows Host

- Some routers drop UDP broadcast packets (`255.255.255.255:48756`).
- **Solution:** Use **Scan QR Code** or **Add Manually** on the Android Devices screen; WebSocket TCP connections on port `48755` do not rely on UDP broadcasts.

## 3. Authentication Error (`Invalid pairing token` or `Revoked`)

- If you rotated the pairing token on Windows, scan the updated QR code or update the token on Android.
- If the device was revoked on the Windows **Devices** tab, delete the device record on Windows (or re-pair via QR) to authorize it again.

## 4. Android Clipboard Does Not Auto-Sync While in Another App

- Starting with **Android 10 (API 29)**, Android prohibits background apps from reading the system clipboard unless they hold window input focus or are the active IME.
- **Expected Behavior:** Copy text in any Android app, switch briefly to NEXCLIP (auto-sync triggers on focus resume) or tap **Copy & Send Current Clipboard**.
