import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/windows_app_state.dart';
import '../theme/nexclip_theme.dart';

/// Manage connected and previously paired Android devices, including revocation.
class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WindowsAppState>();
    final activeIds = state.connectedClients.map((e) => e.deviceId).toSet();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Paired & Connected Devices',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          'Revoking a device immediately disconnects its WebSocket session and blocks future connections using its pairing token.',
          style: TextStyle(color: NexclipTheme.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 18),
        if (state.pairedDevices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No devices have paired yet. Open NEXCLIP on Android and scan the QR code on the Dashboard.',
                style: TextStyle(color: NexclipTheme.textSecondary),
              ),
            ),
          )
        else
          ...state.pairedDevices.map((device) {
            final isOnline = activeIds.contains(device.deviceId);
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (device.isRevoked
                            ? NexclipTheme.coralRed
                            : isOnline
                                ? NexclipTheme.emerald
                                : NexclipTheme.cyanAccent)
                        .withValues(alpha: 0.16),
                    child: Icon(
                      Icons.smartphone_rounded,
                      color: device.isRevoked
                          ? NexclipTheme.coralRed
                          : isOnline
                              ? NexclipTheme.emerald
                              : NexclipTheme.cyanAccent,
                    ),
                  ),
                  title: Text(
                    device.deviceName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'ID: ${device.deviceId} • IP: ${device.host ?? 'Unknown'} • '
                    '${device.isRevoked ? 'REVOKED' : isOnline ? 'Online' : 'Offline'}',
                    style: const TextStyle(
                      color: NexclipTheme.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      if (isOnline)
                        OutlinedButton(
                          onPressed: () =>
                              state.disconnectClient(device.deviceId),
                          child: const Text('Disconnect'),
                        ),
                      if (!device.isRevoked)
                        FilledButton.tonal(
                          onPressed: () =>
                              state.revokePairedDevice(device.deviceId),
                          child: const Text('Revoke'),
                        ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: NexclipTheme.coralRed,
                        ),
                        tooltip: 'Delete record',
                        onPressed: () =>
                            state.removePairedDevice(device.deviceId),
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
