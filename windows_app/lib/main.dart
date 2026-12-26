import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/dashboard_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'state/windows_app_state.dart';
import 'theme/nexclip_theme.dart';
import 'widgets/nexclip_logo.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NexclipWindowsApp());
}

/// Root widget for the NEXCLIP Windows desktop host application.
class NexclipWindowsApp extends StatelessWidget {
  final WindowsAppState? injectedState;
  final bool autoStartServer;
  final bool startClipboardMonitor;

  const NexclipWindowsApp({
    super.key,
    this.injectedState,
    this.autoStartServer = true,
    this.startClipboardMonitor = true,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<WindowsAppState>(
      create: (_) {
        final state = injectedState ?? WindowsAppState();
        unawaited(
          state.initialize(
            autoStartServer: autoStartServer,
            startClipboardMonitor: startClipboardMonitor,
          ),
        );
        return state;
      },
      child: MaterialApp(
        title: 'NEXCLIP',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.dark,
        darkTheme: NexclipTheme.darkTheme(),
        home: const _WindowsShell(),
      ),
    );
  }
}

class _WindowsShell extends StatefulWidget {
  const _WindowsShell();

  @override
  State<_WindowsShell> createState() => _WindowsShellState();
}

class _WindowsShellState extends State<_WindowsShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WindowsAppState>();
    final pages = const [
      DashboardScreen(),
      DevicesScreen(),
      HistoryScreen(),
      SettingsScreen(),
    ];

    return Scaffold(
      body: Stack(
        children: [
          Row(
            children: [
              Container(
                width: 224,
                decoration: const BoxDecoration(
                  color: NexclipTheme.bgSurface,
                  border: Border(
                    right: BorderSide(color: NexclipTheme.borderGlow, width: 1),
                  ),
                ),
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(18, 22, 18, 20),
                      child: Row(
                        children: [
                          NexclipLogo(size: 40),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'NEXCLIP',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.3,
                                  ),
                                ),
                                Text(
                                  'Your Clipboard. Everywhere.',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: NexclipTheme.cyanAccent,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    _navItem(0, Icons.dashboard_rounded, 'Dashboard'),
                    _navItem(1, Icons.devices_rounded, 'Devices'),
                    _navItem(2, Icons.history_rounded, 'History'),
                    _navItem(3, Icons.settings_rounded, 'Settings'),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: OutlinedButton.icon(
                        onPressed: state.trayService.hideToTray,
                        icon: const Icon(Icons.minimize_rounded, size: 18),
                        label: const Text('Hide to Tray'),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _selectedIndex,
                  children: pages,
                ),
              ),
            ],
          ),
          if (state.isDraggingFiles)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: NexclipTheme.bgDeep.withValues(alpha: 0.84),
                  padding: const EdgeInsets.all(28),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      color: NexclipTheme.cyanAccent.withValues(alpha: 0.08),
                      border: Border.all(
                        color: NexclipTheme.cyanAccent,
                        width: 2.5,
                      ),
                    ),
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_upload_rounded,
                            size: 64,
                            color: NexclipTheme.cyanAccent,
                          ),
                          SizedBox(height: 14),
                          Text(
                            'Drop files to send to Android',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: NexclipTheme.textPrimary,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Supports any file up to 2 GB over local Wi-Fi',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: NexclipTheme.cyanAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label) {
    final selected = _selectedIndex == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: selected
            ? NexclipTheme.cyanAccent.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: Icon(
            icon,
            color: selected
                ? NexclipTheme.cyanAccent
                : NexclipTheme.textSecondary,
          ),
          title: Text(
            label,
            style: TextStyle(
              color:
                  selected ? NexclipTheme.cyanAccent : NexclipTheme.textPrimary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          onTap: () => setState(() => _selectedIndex = index),
        ),
      ),
    );
  }
}
