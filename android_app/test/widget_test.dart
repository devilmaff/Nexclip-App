import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexclip_android/main.dart';
import 'package:nexclip_android/services/android_clipboard_service.dart';
import 'package:nexclip_android/services/android_notification_service.dart';
import 'package:nexclip_android/services/android_settings_service.dart';
import 'package:nexclip_android/state/android_app_state.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestClipboardService extends AndroidClipboardService {
  String? current = 'Initial phone text';

  @override
  Future<void> initialize() async {}

  @override
  Future<void> startListening() async {}

  @override
  Future<void> stopListening() async {}

  @override
  Future<String?> readText() async => current;

  @override
  Future<void> writeText(String text) async {
    current = text;
  }
}

class _TestNotificationService extends AndroidNotificationService {
  @override
  Future<void> initialize({
    Future<void> Function(String filePath)? onOpenFile,
  }) async {}

  @override
  Future<void> showIncomingSyncNotification({
    required String sourceDeviceName,
    required String preview,
    required bool maskContent,
  }) async {}
}

void main() {
  testWidgets('NEXCLIP Android shell renders all tabs and syncs text', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final clipboardRepo = InMemoryClipboardRepository();
    final deviceRepo = InMemoryPairedDeviceRepository();
    final transferRepo = InMemoryFileTransferRepository();
    final testClip = _TestClipboardService();

    final state = AndroidAppState(
      clipboardService: testClip,
      historyRepository: clipboardRepo,
      deviceRepository: deviceRepo,
      fileTransferRepository: transferRepo,
      settingsService: AndroidSettingsService(),
      notificationService: _TestNotificationService(),
    );

    await tester.runAsync(() => state.initialize(startNetworking: false));

    await tester.pumpWidget(
      NexclipAndroidApp(injectedState: state, startNetworking: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('NEXCLIP'), findsOneWidget);
    expect(find.text('Your Clipboard. Everywhere.'), findsOneWidget);
    expect(find.text('Copy & Send Current Clipboard'), findsOneWidget);

    // Navigate through Devices, History, Settings tabs
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Scan QR Code'), findsOneWidget);
    expect(find.text('Add Manually'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Automatic Sync (Foreground)'), findsOneWidget);
    expect(find.text('Bluetooth Low Energy Backup'), findsOneWidget);

    // Verify connecting to a real loopback server and syncing clipboard text
    await tester.runAsync(() async {
      final server = NexclipWsServer(
        serverDeviceId: 'win-test',
        serverDeviceName: 'Test PC',
        initialPairingToken: 'tok-12345',
      );
      final status = await server.start(
        port: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );

      final receivedOnServer = <String>[];
      final sub = server.messages.listen((m) {
        if (m.type == SyncMessageType.clipboard) {
          receivedOnServer.add(m.content);
        }
      });

      await state.addManualDevice(
        host: '127.0.0.1',
        port: status.port,
        token: 'tok-12345',
        name: 'Test PC',
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final sent = await state.sendCurrentClipboardManually();
      expect(sent, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(receivedOnServer, contains('Initial phone text'));

      await sub.cancel();
      await state.disconnect();
      await server.dispose();
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
