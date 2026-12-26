import 'dart:async';
import 'dart:io';

import 'package:nexclip_core/nexclip_core.dart';
import 'package:test/test.dart';

class FakeClipboardAdapter implements PlatformClipboardAdapter {
  String? currentText;
  final List<String> writes = <String>[];

  FakeClipboardAdapter([this.currentText]);

  @override
  Future<String?> readText() async => currentText;

  @override
  Future<void> writeText(String text) async {
    currentText = text;
    writes.add(text);
  }
}

void main() {
  group('Models & Security', () {
    test('SyncMessage round-trip preserves canonical fields', () {
      final msg = SyncMessage.create(
        type: SyncMessageType.clipboard,
        deviceId: 'device-001',
        deviceName: 'Pixel 9',
        platform: 'android',
        content: 'Hello NEXCLIP',
      );

      final raw = msg.toJsonString();
      final parsed = SyncMessage.fromJsonString(raw);
      expect(parsed.id, msg.id);
      expect(parsed.type, SyncMessageType.clipboard);
      expect(parsed.deviceId, 'device-001');
      expect(parsed.content, 'Hello NEXCLIP');
      expect(DateTime.tryParse(parsed.timestamp), isNotNull);
    });

    test('PairingPayload QR round-trip and validation', () {
      const payload = PairingPayload(
        host: '192.168.1.42',
        port: 48755,
        token: 'SecretToken12345',
        serverId: 'win-001',
        serverName: 'Workstation',
        tls: false,
      );

      final qr = payload.toQrString();
      final decoded = PairingPayload.fromQrString(qr);
      expect(decoded.host, '192.168.1.42');
      expect(decoded.port, 48755);
      expect(decoded.token, 'SecretToken12345');
      expect(decoded.serverId, 'win-001');
      expect(decoded.serverName, 'Workstation');

      expect(
        () => PairingPayload.fromQrString('{"app":"OTHER"}'),
        throwsFormatException,
      );
    });

    test('Sensitivity guard flags secrets and allows normal prose/URLs', () {
      expect(SecurityService.isLikelySensitive('password=MySecret123!'), isTrue);
      expect(SecurityService.isLikelySensitive('ghp_abcdefghijklmnopqrstuvwxyz123456'), isTrue);
      expect(SecurityService.isLikelySensitive('P@ssw0rd!9876'), isTrue);
      expect(
        SecurityService.isLikelySensitive('-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----'),
        isTrue,
      );

      expect(SecurityService.isLikelySensitive('Hello NEXCLIP'), isFalse);
      expect(SecurityService.isLikelySensitive('https://flutter.dev/docs/get-started'), isFalse);
      expect(SecurityService.isLikelySensitive('Meet at 5pm near Cafe'), isFalse);
    });
  });

  group('ClipboardSyncGuard & History', () {
    test('Prevents duplicate message IDs and echo loops', () {
      final guard = ClipboardSyncGuard(
        remoteSuppressionWindow: const Duration(seconds: 3),
      );

      expect(guard.markMessageIfNew('msg-1'), isTrue);
      expect(guard.markMessageIfNew('msg-1'), isFalse);

      final now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      guard.recordRemoteWrite('Synced from phone', now: now);

      // Immediate local monitor event for the same text must be suppressed.
      expect(
        guard.shouldBroadcastLocalChange(
          'Synced from phone',
          now: now.add(const Duration(milliseconds: 500)),
        ),
        isFalse,
      );

      // Different user copy is allowed immediately.
      expect(
        guard.shouldBroadcastLocalChange(
          'New user copy',
          now: now.add(const Duration(milliseconds: 600)),
        ),
        isTrue,
      );

      // Re-copying the exact same text without changing is suppressed when dedup enabled.
      expect(
        guard.shouldBroadcastLocalChange(
          'New user copy',
          now: now.add(const Duration(seconds: 1)),
        ),
        isFalse,
      );
    });

    test('InMemoryClipboardRepository preserves pinned items on trim', () async {
      final repo = InMemoryClipboardRepository();
      await repo.insertItem(
        ClipboardItem(
          id: 'pin-1',
          content: 'Pinned snippet',
          contentHash: SecurityService.hashContent('Pinned snippet'),
          sourceDeviceId: 'win-1',
          sourceDeviceName: 'Laptop',
          direction: ClipboardDirection.local,
          timestamp: DateTime.utc(2026, 1, 1),
          pinned: true,
        ),
        maxItems: 2,
      );
      await repo.insertItem(
        ClipboardItem(
          id: 'norm-1',
          content: 'Older normal',
          contentHash: SecurityService.hashContent('Older normal'),
          sourceDeviceId: 'win-1',
          sourceDeviceName: 'Laptop',
          direction: ClipboardDirection.local,
          timestamp: DateTime.utc(2026, 1, 2),
        ),
        maxItems: 2,
      );
      await repo.insertItem(
        ClipboardItem(
          id: 'norm-2',
          content: 'Newest normal',
          contentHash: SecurityService.hashContent('Newest normal'),
          sourceDeviceId: 'win-1',
          sourceDeviceName: 'Laptop',
          direction: ClipboardDirection.local,
          timestamp: DateTime.utc(2026, 1, 3),
        ),
        maxItems: 2,
      );

      final items = await repo.getHistory();
      expect(items.length, 2);
      expect(items.any((i) => i.id == 'pin-1'), isTrue);
      expect(items.any((i) => i.id == 'norm-2'), isTrue);
    });
  });

  group('End-to-End WebSocket Sync (Android <-> Windows)', () {
    test('Bidirectional sync, large text, multi-device relay, and loop prevention', () async {
      const token = 'test-pair-token-999';
      final server = NexclipWsServer(
        serverDeviceId: 'win-host-1',
        serverDeviceName: 'Windows Laptop',
        initialPairingToken: token,
      );
      final status = await server.start(
        port: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );
      expect(status.isRunning, isTrue);
      final port = status.port;

      final winClipboard = FakeClipboardAdapter();
      final winRepo = InMemoryClipboardRepository();
      final winController = NexclipSyncController(
        clipboardAdapter: winClipboard,
        historyRepository: winRepo,
        initialSettings: const AppSettings(
          deviceId: 'win-host-1',
          deviceName: 'Windows Laptop',
        ),
        sendOutboundMessage: (msg) async {
          final count = await server.broadcast(msg);
          return count > 0;
        },
      );
      final serverMsgSub = server.messages.listen((msg) {
        unawaited(winController.handleIncomingMessage(msg));
      });

      final android1Clipboard = FakeClipboardAdapter();
      final android1Repo = InMemoryClipboardRepository();
      final client1 = NexclipWsClient(
        deviceId: 'android-1',
        deviceName: 'Pixel 9',
      );
      final android1Controller = NexclipSyncController(
        clipboardAdapter: android1Clipboard,
        historyRepository: android1Repo,
        initialSettings: const AppSettings(
          deviceId: 'android-1',
          deviceName: 'Pixel 9',
        ),
        sendOutboundMessage: (msg) async => client1.sendMessage(msg),
      );
      final client1MsgSub = client1.messages.listen((msg) {
        unawaited(android1Controller.handleIncomingMessage(msg));
      });

      final android2Clipboard = FakeClipboardAdapter();
      final android2Repo = InMemoryClipboardRepository();
      final client2 = NexclipWsClient(
        deviceId: 'android-2',
        deviceName: 'Galaxy S24',
      );
      final android2Controller = NexclipSyncController(
        clipboardAdapter: android2Clipboard,
        historyRepository: android2Repo,
        initialSettings: const AppSettings(
          deviceId: 'android-2',
          deviceName: 'Galaxy S24',
        ),
        sendOutboundMessage: (msg) async => client2.sendMessage(msg),
      );
      final client2MsgSub = client2.messages.listen((msg) {
        unawaited(android2Controller.handleIncomingMessage(msg));
      });

      await client1.connect(host: '127.0.0.1', port: port, token: token);
      await client2.connect(host: '127.0.0.1', port: port, token: token);
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(client1.isConnected, isTrue);
      expect(client2.isConnected, isTrue);
      expect(server.connectedClients.length, 2);

      // 1. Android-1 -> Windows + Android-2 relay
      await android1Controller.sendClipboardText(
        text: 'Copied on Pixel',
        platformName: 'android',
        isManual: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(winClipboard.currentText, 'Copied on Pixel');
      expect(android2Clipboard.currentText, 'Copied on Pixel');
      expect(android1Clipboard.writes, isEmpty);

      // 2. Windows -> Android-1 & Android-2
      await winController.sendClipboardText(
        text: 'Copied on Windows',
        platformName: 'windows',
        isManual: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(android1Clipboard.currentText, 'Copied on Windows');
      expect(android2Clipboard.currentText, 'Copied on Windows');

      // Loop guard check: Windows clipboard watcher firing on 'Copied on Pixel'
      // or Android auto-sync firing on 'Copied on Windows' must NOT echo back.
      final looped = await android1Controller.sendClipboardText(
        text: 'Copied on Windows',
        platformName: 'android',
        isManual: false,
      );
      expect(looped, isNull);

      // 3. Large text transfer (~250 KB)
      final largeText = List<String>.filled(5000, 'NEXCLIP_LARGE_PAYLOAD_0123456789_').join();
      await android1Controller.sendClipboardText(
        text: largeText,
        platformName: 'android',
        isManual: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(winClipboard.currentText, largeText);

      // 4. Unauthorized client rejection & device revocation
      final rogue = NexclipWsClient(deviceId: 'rogue-1', deviceName: 'Rogue');
      await rogue.connect(
        host: '127.0.0.1',
        port: port,
        token: 'wrong-token',
        autoReconnect: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(rogue.state, NexclipConnectionState.error);
      expect(server.connectedClients.length, 2);

      await server.revokeDevice('android-2');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(server.connectedClients.length, 1);
      expect(client2.state, NexclipConnectionState.error);

      await rogue.dispose();
      await client1MsgSub.cancel();
      await client2MsgSub.cancel();
      await serverMsgSub.cancel();
      await client1.dispose();
      await client2.dispose();
      await server.dispose();
    });

    test('Automatic reconnection after server restart', () async {
      const token = 'reconnect-token-123';
      final server = NexclipWsServer(
        serverDeviceId: 'win-reconn',
        serverDeviceName: 'Laptop',
        initialPairingToken: token,
      );
      final initial = await server.start(
        port: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );
      final port = initial.port;

      final client = NexclipWsClient(
        deviceId: 'android-reconn',
        deviceName: 'Phone',
      );
      await client.connect(
        host: '127.0.0.1',
        port: port,
        token: token,
        autoReconnect: true,
        reconnectDelay: const Duration(milliseconds: 200),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(client.isConnected, isTrue);

      // Stop server -> client enters reconnecting
      await server.stop();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(
        client.state,
        anyOf(
          NexclipConnectionState.reconnecting,
          NexclipConnectionState.connecting,
        ),
      );

      // Restart server on same port -> client automatically reconnects
      await server.start(port: port, bindAddress: InternetAddress.loopbackIPv4);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(client.isConnected, isTrue);

      await client.dispose();
      await server.dispose();
    });
  });

  group('Streaming File Transfers (Up to 2 GB)', () {
    test('Streams file upload (Android -> Windows) and download (Windows -> Android)', () async {
      const token = 'file-token-123';
      final tempDir = await Directory.systemTemp.createTemp('nexclip_xfer_');
      final incomingDir = Directory('${tempDir.path}/incoming');
      final server = NexclipWsServer(
        serverDeviceId: 'win-file-1',
        serverDeviceName: 'Laptop',
        initialPairingToken: token,
        incomingFilesDirectory: incomingDir,
      );
      final status = await server.start(
        port: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );

      final completedEvents = <FileTransferRecord>[];
      final sub = server.fileTransferStream.listen((record) {
        if (record.status == FileTransferStatus.completed) {
          completedEvents.add(record);
        }
      });

      // Create a 4 MB test file to verify multi-chunk streaming
      final sourceFile = File('${tempDir.path}/sample_payload.bin');
      final chunk = List<int>.filled(64 * 1024, 0xAB);
      final sink = sourceFile.openWrite();
      for (var i = 0; i < 64; i++) {
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      expect(await sourceFile.length(), 4 * 1024 * 1024);

      // 1. Upload Android -> Windows
      var uploadProgressCalls = 0;
      await NexclipFileTransferClient.uploadFile(
        host: '127.0.0.1',
        port: status.port,
        token: token,
        deviceId: 'android-1',
        deviceName: 'Pixel 9',
        transferId: 'xfer-up-1',
        file: sourceFile,
        onProgress: (sent, total) {
          uploadProgressCalls++;
          expect(sent <= total, isTrue);
        },
      );
      expect(uploadProgressCalls, greaterThan(0));
      final savedUpload = File('${incomingDir.path}/sample_payload.bin');
      expect(await savedUpload.exists(), isTrue);
      expect(await savedUpload.length(), 4 * 1024 * 1024);

      // 2. Host & Download Windows -> Android
      final hosted = await server.registerHostedFile(sourceFile);
      final downloadedDest = '${tempDir.path}/downloaded.bin';
      final downloadedFile = await NexclipFileTransferClient.downloadFile(
        host: '127.0.0.1',
        port: status.port,
        token: hosted.transferToken!,
        transferId: hosted.transferId,
        destinationPath: downloadedDest,
        expectedBytes: hosted.byteLength,
      );
      expect(await downloadedFile.exists(), isTrue);
      expect(await downloadedFile.length(), 4 * 1024 * 1024);

      // 3. Reject unauthorized upload
      await expectLater(
        () => NexclipFileTransferClient.uploadFile(
          host: '127.0.0.1',
          port: status.port,
          token: 'bad-token',
          deviceId: 'rogue',
          deviceName: 'Rogue',
          transferId: 'xfer-bad',
          file: sourceFile,
        ),
        throwsA(isA<HttpException>()),
      );

      // 4. Reject > 2 GiB limit constant formatting check
      expect(nexclipMaxFileSizeBytes, 2 * 1024 * 1024 * 1024);
      expect(FileTransferRecord.formatBytes(nexclipMaxFileSizeBytes), '2.00 GB');
      expect(completedEvents.length, 2);

      // 5. FileTransferRecord serialization & InMemoryFileTransferRepository
      final repo = InMemoryFileTransferRepository();
      final roundTrip = FileTransferRecord.fromMap(completedEvents.first.toMap());
      await repo.upsertTransfer(roundTrip);
      final found = await repo.getTransfers(query: 'sample_payload');
      expect(found.length, 1);
      expect(found.first.byteLength, 4 * 1024 * 1024);

      await sub.cancel();
      await server.dispose();
      await tempDir.delete(recursive: true);
    });
  });
}
