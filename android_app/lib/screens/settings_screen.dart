import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/android_app_state.dart';
import '../theme/nexclip_theme.dart';

/// Android settings screen covering sync modes, Wi-Fi config, Bluetooth Phase 4
/// placeholder, notifications, privacy safeguards, and history limits.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _editDeviceName(
    BuildContext context,
    AndroidAppState state,
  ) async {
    final ctrl = TextEditingController(text: state.settings.deviceName);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NexclipTheme.bgSurface,
        title: const Text('Android Device Name'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Device Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != null && saved.isNotEmpty) {
      await state.updateSettings(state.settings.copyWith(deviceName: saved));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AndroidAppState>();
    final s = state.settings;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        const Text(
          'Synchronization',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: NexclipTheme.cyanAccent,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Automatic Sync (Foreground)'),
                subtitle: const Text(
                  'Sync clipboard changes automatically while NEXCLIP is open & focused.',
                ),
                value: s.autoSync && !s.manualSyncOnly,
                onChanged: (v) => state.updateSettings(
                  s.copyWith(autoSync: v, manualSyncOnly: !v),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Manual Synchronization Only'),
                subtitle: const Text(
                  'Only send clipboard text when you tap Copy & Send.',
                ),
                value: s.manualSyncOnly,
                onChanged: (v) => state.updateSettings(
                  s.copyWith(manualSyncOnly: v, autoSync: !v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        const Text(
          'Wi-Fi & Transport',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: NexclipTheme.cyanAccent,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              ListTile(
                title: const Text('Device Display Name'),
                subtitle: Text(s.deviceName),
                trailing: const Icon(Icons.edit_rounded, size: 18),
                onTap: () => _editDeviceName(context, state),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Auto-Reconnect on Wi-Fi Drop'),
                subtitle: Text(
                  'Retry every ${s.reconnectIntervalSeconds}s when disconnected.',
                ),
                value: s.autoReconnect,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(autoReconnect: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Prefer TLS (wss://)'),
                subtitle: const Text(
                  'Use encrypted WebSocket when host provides a TLS certificate.',
                ),
                value: s.useTls,
                onChanged: (v) => state.updateSettings(s.copyWith(useTls: v)),
              ),
              const Divider(height: 1),
              const ListTile(
                leading: Icon(Icons.bluetooth_disabled_rounded),
                title: Text('Bluetooth Low Energy Backup'),
                subtitle: Text(
                  'Phase 4 roadmap — Wi-Fi is the active transport. BLE backup is not yet implemented.',
                ),
                trailing: Chip(label: Text('Phase 4')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        const Text(
          'Notifications & Privacy',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: NexclipTheme.cyanAccent,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Incoming Sync Notifications'),
                subtitle: const Text(
                  'Show a quiet notification when Windows sends clipboard text.',
                ),
                value: s.enableNotifications,
                onChanged: (v) async {
                  if (v) {
                    await state.notificationService
                        .requestPermissionIfNeeded();
                  }
                  await state.updateSettings(
                    s.copyWith(enableNotifications: v),
                  );
                },
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Save Clipboard History'),
                subtitle: const Text(
                  'Store synced text locally in SQLite (never uploaded to any cloud).',
                ),
                value: s.enableHistory,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(enableHistory: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Skip Sensitive Auto-Sync'),
                subtitle: const Text(
                  'Block automatic sync for detected passwords, API keys, and tokens.',
                ),
                value: s.skipSensitiveAutoSync,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(skipSensitiveAutoSync: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Mask Sensitive History Items'),
                subtitle: const Text(
                  'Hide sensitive entries until revealed manually.',
                ),
                value: s.maskSensitiveContent,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(maskSensitiveContent: v)),
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('Maximum History Size'),
                subtitle: Text('Keep up to ${s.maxHistoryItems} items'),
                trailing: DropdownButton<int>(
                  value: [50, 100, 200, 500].contains(s.maxHistoryItems)
                      ? s.maxHistoryItems
                      : 200,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 50, child: Text('50')),
                    DropdownMenuItem(value: 100, child: Text('100')),
                    DropdownMenuItem(value: 200, child: Text('200')),
                    DropdownMenuItem(value: 500, child: Text('500')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      state.updateSettings(s.copyWith(maxHistoryItems: v));
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // OS Permission Explanation Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Android OS Clipboard & Permission Guide',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: NexclipTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '• Clipboard: Android 10+ allows reading clipboard only when NEXCLIP is the active focused app.\n'
                  '• Camera: Used only on demand when scanning your Windows QR code.\n'
                  '• Local Network: Keeps all clipboard text strictly on your Wi-Fi LAN.\n'
                  '• Device ID: ${s.deviceId}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: NexclipTheme.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
