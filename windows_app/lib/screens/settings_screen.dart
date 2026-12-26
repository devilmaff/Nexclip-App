import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:provider/provider.dart';

import '../state/windows_app_state.dart';
import '../theme/nexclip_theme.dart';

/// Windows desktop settings covering server port, clipboard automation,
/// system tray, startup registry, TLS certificates, and privacy safeguards.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _certController = TextEditingController();
  final TextEditingController _keyController = TextEditingController();
  bool _syncedControllers = false;

  @override
  void dispose() {
    _portController.dispose();
    _nameController.dispose();
    _certController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WindowsAppState>();
    final s = state.settings;

    if (!_syncedControllers && state.initialized) {
      _portController.text = s.serverPort.toString();
      _nameController.text = s.deviceName;
      _certController.text = state.tlsCertPath ?? '';
      _keyController.text = state.tlsKeyPath ?? '';
      _syncedControllers = true;
    }

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Windows Desktop Settings',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Host Identity & Network',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: NexclipTheme.cyanAccent,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Laptop Display Name',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _portController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'WebSocket Port',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: () {
                        final port = int.tryParse(_portController.text.trim()) ??
                            AppSettings.defaultPort;
                        final name = _nameController.text.trim();
                        state.updateSettings(
                          s.copyWith(
                            deviceName: name.isNotEmpty ? name : s.deviceName,
                            serverPort: (port > 1024 && port <= 65535)
                                ? port
                                : s.serverPort,
                          ),
                        );
                      },
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Automatic Clipboard Monitoring'),
                subtitle: const Text(
                  'Monitor Windows Ctrl+C changes and push automatically to paired Android devices.',
                ),
                value: s.autoSync && !s.manualSyncOnly,
                onChanged: (v) => state.updateSettings(
                  s.copyWith(autoSync: v, manualSyncOnly: !v),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Minimize to System Tray on Close'),
                subtitle: const Text(
                  'Keep NEXCLIP running in the Windows notification tray when closing the window.',
                ),
                value: s.minimizeToTray,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(minimizeToTray: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Start with Windows'),
                subtitle: const Text(
                  'Launch NEXCLIP automatically on user sign-in (HKCU Run).',
                ),
                value: s.startWithWindows,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(startWithWindows: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('System Tray Notifications'),
                subtitle: const Text(
                  'Show Windows notifications for device connections and incoming text.',
                ),
                value: s.enableNotifications,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(enableNotifications: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Save Local Clipboard History (SQLite)'),
                value: s.enableHistory,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(enableHistory: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Skip Sensitive Auto-Sync'),
                subtitle: const Text(
                  'Prevent automatic sync of detected passwords, API keys, and tokens.',
                ),
                value: s.skipSensitiveAutoSync,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(skipSensitiveAutoSync: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Mask Sensitive History Entries'),
                value: s.maskSensitiveContent,
                onChanged: (v) =>
                    state.updateSettings(s.copyWith(maskSensitiveContent: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Enable TLS (wss://) with Local PEM Cert'),
                subtitle: const Text(
                  'Optional encrypted WebSocket transport when PEM cert & private key paths are configured.',
                ),
                value: s.useTls,
                onChanged: (v) => state.updateSettings(
                  s.copyWith(useTls: v),
                  tlsCertPath: _certController.text.trim(),
                  tlsKeyPath: _keyController.text.trim(),
                ),
              ),
              if (s.useTls)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    children: [
                      TextField(
                        controller: _certController,
                        decoration: const InputDecoration(
                          labelText: 'Certificate PEM Path',
                          hintText: r'C:\certs\nexclip_cert.pem',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _keyController,
                        decoration: const InputDecoration(
                          labelText: 'Private Key PEM Path',
                          hintText: r'C:\certs\nexclip_key.pem',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          onPressed: () => state.updateSettings(
                            s,
                            tlsCertPath: _certController.text.trim(),
                            tlsKeyPath: _keyController.text.trim(),
                          ),
                          child: const Text('Save & Restart TLS Server'),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 1),
              const ListTile(
                leading: Icon(Icons.bluetooth_disabled_rounded),
                title: Text('Bluetooth Low Energy Backup'),
                subtitle: Text(
                  'Phase 4 roadmap — Wi-Fi WebSocket server is the active transport.',
                ),
                trailing: Chip(label: Text('Phase 4')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
