import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/dashboard_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'state/android_app_state.dart';
import 'theme/nexclip_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NexclipAndroidApp());
}

/// Root widget for the NEXCLIP Android application.
class NexclipAndroidApp extends StatelessWidget {
  final AndroidAppState? injectedState;
  final bool startNetworking;

  const NexclipAndroidApp({
    super.key,
    this.injectedState,
    this.startNetworking = true,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AndroidAppState>(
      create: (_) {
        final state = injectedState ?? AndroidAppState();
        unawaited(state.initialize(startNetworking: startNetworking));
        return state;
      },
      child: MaterialApp(
        title: 'NEXCLIP',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.dark,
        darkTheme: NexclipTheme.darkTheme(),
        home: const _AndroidShell(),
      ),
    );
  }
}

class _AndroidShell extends StatefulWidget {
  const _AndroidShell();

  @override
  State<_AndroidShell> createState() => _AndroidShellState();
}

class _AndroidShellState extends State<_AndroidShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(
        onOpenDevices: () => setState(() => _selectedIndex = 1),
        onOpenHistory: () => setState(() => _selectedIndex = 2),
      ),
      const DevicesScreen(),
      const HistoryScreen(),
      const SettingsScreen(),
    ];

    const titles = ['Dashboard', 'Devices', 'History', 'Settings'];

    return Scaffold(
      appBar: _selectedIndex == 0
          ? null
          : AppBar(title: Text(titles[_selectedIndex])),
      body: SafeArea(
        child: IndexedStack(
          index: _selectedIndex,
          children: pages,
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.devices_outlined),
            selectedIcon: Icon(Icons.devices_rounded),
            label: 'Devices',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
