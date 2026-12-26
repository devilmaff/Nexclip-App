import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:nexclip_windows/main.dart';
import 'package:nexclip_windows/services/windows_clipboard_service.dart';
import 'package:nexclip_windows/services/windows_settings_service.dart';
import 'package:nexclip_windows/services/windows_tray_service.dart';
import 'package:nexclip_windows/state/windows_app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestWindowsClipboardService extends WindowsClipboardService {
  String? current = 'Initial Windows Clipboard';

  @override
  Future<String?> readText() async => current;

  @override
  Future<void> writeText(String text) async {
    current = text;
  }
}

class _TestTrayService extends WindowsTrayService {
  final List<String> notifications = <String>[];

  @override
  Future<void> setMinimizeToTray(bool enabled) async {}

  @override
  Future<void> showNotification(String title, String body) async {
    notifications.add('$title: $body');
  }
}

void main() {
  testWidgets('NEXCLIP Windows desktop shell pairs, syncs, and revokes', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});

    final clipboardRepo = InMemoryClipboardRepository();
    final deviceRepo = InMemoryPairedDeviceRepository();
    final transferRepo = InMemoryFileTransferRepository();
    final testClip = _TestWindowsClipboardService();
    final testTray = _TestTrayService();

    final state = WindowsAppState(
      clipboardService: testClip,
      historyRepository: clipboardRepo,
      deviceRepository: deviceRepo,
      fileTransferRepository: transferRepo,
      settingsService: WindowsSettingsService(),
      trayService: testTray,
    );

    await tester.runAsync(
      () => state.initialize(
        autoStartServer: false,
        startClipboardMonitor: false,
      ),
    );

    await tester.pumpWidget(
      NexclipWindowsApp(
        injectedState: state,
        autoStartServer: false,
        startClipboardMonitor: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('NEXCLIP'), findsOneWidget);
    expect(find.text('Instant QR Pairing'), findsOneWidget);

    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Paired & Connected Devices'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Windows Desktop Settings'), findsOneWidget);
    expect(find.text('Minimize to System Tray on Close'), findsOneWidget);

    // End-to-end loopback pairing + bidirectional sync + revocation
    await tester.runAsync(() async {
      await state.startServer(bindAddress: InternetAddress.loopbackIPv4);
      expect(state.serverStatus.isRunning, isTrue);

      final client = NexclipWsClient(
        deviceId: 'android-pixel',
        deviceName: 'Pixel 9',
      );
      final receivedOnAndroid = <String>[];
      final sub = client.messages.listen((m) {
        if (m.type == SyncMessageType.clipboard) {
          receivedOnAndroid.add(m.content);
        }
      });

      await client.connect(
        host: '127.0.0.1',
        port: state.serverStatus.port,
        token: state.pairingToken,
        autoReconnect: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(client.isConnected, isTrue);
      expect(state.connectedClients.length, 1);

      // Windows -> Android
      final sent = await state.sendTextToClients('Hello from Windows!');
      expect(sent, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(receivedOnAndroid, contains('Hello from Windows!'));

      // Android -> Windows
      client.sendMessage(
        SyncMessage.create(
          type: SyncMessageType.clipboard,
          deviceId: 'android-pixel',
          deviceName: 'Pixel 9',
          platform: 'android',
          content: 'Hello from Android!',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(testClip.current, 'Hello from Android!');

      // Revoke device
      await state.revokePairedDevice('android-pixel');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(state.connectedClients, isEmpty);
      expect(client.state, NexclipConnectionState.error);

      await sub.cancel();
      await client.dispose();
      await state.stopServer();
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
