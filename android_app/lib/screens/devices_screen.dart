import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../state/android_app_state.dart';
import '../theme/nexclip_theme.dart';
import 'qr_scanner_screen.dart';

/// Manage paired laptops, scan QR codes, discover LAN hosts, or connect manually.
class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});

  Future<void> _startQrPairing(BuildContext context, AndroidAppState state) async {
    final status = await Permission.camera.status;
    if (!status.isGranted) {
      if (!context.mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: NexclipTheme.bgSurface,
          title: const Text('Camera Permission Needed'),
          content: const Text(
            'NEXCLIP uses the camera solely to scan the local Wi-Fi pairing QR code shown on your Windows laptop. No images are saved or uploaded.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Allow Camera'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
      final requested = await Permission.camera.request();
      if (!requested.isGranted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Camera permission denied. You can still pair manually.'),
            ),
          );
        }
        return;
      }
    }

    if (!context.mounted) return;
    final qrRaw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (qrRaw == null || qrRaw.isEmpty) return;

    try {
      await state.pairAndConnectFromQr(qrRaw);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Paired and connecting to Windows host...')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('QR pairing failed: $e')),
        );
      }
    }
  }

  Future<void> _showManualPairDialog(
    BuildContext context,
    AndroidAppState state, {
    DiscoveredDevice? prefill,
  }) async {
    final hostCtrl = TextEditingController(text: prefill?.host ?? '');
    final portCtrl = TextEditingController(
      text: (prefill?.port ?? state.settings.serverPort).toString(),
    );
    final tokenCtrl = TextEditingController();
    final nameCtrl = TextEditingController(text: prefill?.serverName ?? '');
    var useTls = prefill?.tls ?? state.settings.useTls;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: NexclipTheme.bgSurface,
          title: const Text('Connect to Windows Host'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Laptop Name (optional)',
                    hintText: 'Workstation',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: hostCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Windows Local IP Address',
                    hintText: '192.168.1.25',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: portCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    hintText: '48755',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Pairing Token',
                    hintText: 'Shown on Windows dashboard',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: useTls,
                  onChanged: (v) => setDialogState(() => useTls = v),
                  title: const Text('Use TLS (wss://)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Connect'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      final host = hostCtrl.text.trim();
      final port = int.tryParse(portCtrl.text.trim()) ?? AppSettings.defaultPort;
      final token = tokenCtrl.text.trim();
      if (host.isEmpty || token.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Both IP address and pairing token are required.'),
            ),
          );
        }
        return;
      }
      await state.addManualDevice(
        host: host,
        port: port,
        token: token,
        name: nameCtrl.text.trim(),
        useTls: useTls,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AndroidAppState>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _startQrPairing(context, state),
                style: FilledButton.styleFrom(
                  backgroundColor: NexclipTheme.cyanAccent,
                  foregroundColor: NexclipTheme.bgDeep,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text(
                  'Scan QR Code',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showManualPairDialog(context, state),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.add_link_rounded),
                label: const Text('Add Manually'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // LAN Discovery Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Discovered on Local Wi-Fi',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: NexclipTheme.textPrimary,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: state.refreshLanDiscovery,
              tooltip: 'Rescan local network',
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (state.discoveredDevices.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Listening on UDP port ${state.settings.discoveryPort} for nearby NEXCLIP Windows hosts. Ensure both devices share the same Wi-Fi network.',
                style: const TextStyle(
                  color: NexclipTheme.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ),
          )
        else
          ...state.discoveredDevices.map(
            (d) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.wifi_tethering_rounded,
                    color: NexclipTheme.cyanAccent,
                  ),
                  title: Text(d.serverName),
                  subtitle: Text('${d.host}:${d.port}'),
                  trailing: FilledButton.tonal(
                    onPressed: () =>
                        _showManualPairDialog(context, state, prefill: d),
                    child: const Text('Pair'),
                  ),
                ),
              ),
            ),
          ),

        const SizedBox(height: 20),
        const Text(
          'Paired Devices',
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            color: NexclipTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        if (state.pairedDevices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'No paired Windows devices yet. Scan the QR code on your Windows app or enter the IP and pairing token.',
                style: TextStyle(color: NexclipTheme.textSecondary),
              ),
            ),
          )
        else
          ...state.pairedDevices.map((device) {
            final isCurrent = state.activeDevice?.deviceId == device.deviceId &&
                state.connectionState == NexclipConnectionState.connected;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.computer_rounded,
                            color: isCurrent
                                ? NexclipTheme.emerald
                                : NexclipTheme.cyanAccent,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  device.deviceName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                                Text(
                                  '${device.host ?? '?'}:${device.port ?? 48755}',
                                  style: const TextStyle(
                                    color: NexclipTheme.textSecondary,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: NexclipTheme.coralRed,
                            ),
                            tooltip: 'Remove paired device',
                            onPressed: () =>
                                state.removePairedDevice(device.deviceId),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (isCurrent)
                            OutlinedButton(
                              onPressed: state.disconnect,
                              child: const Text('Disconnect'),
                            )
                          else
                            FilledButton.tonal(
                              onPressed: () => state.connectToDevice(device),
                              child: const Text('Connect'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}
