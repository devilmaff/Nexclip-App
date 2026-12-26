import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/windows_clipboard_service.dart';
import '../services/windows_drop_service.dart';
import '../services/windows_settings_service.dart';
import '../services/windows_sqlite_repository.dart';
import '../services/windows_tray_service.dart';

/// Central state coordinator for the NEXCLIP Windows desktop host.
class WindowsAppState extends ChangeNotifier {
  final WindowsClipboardService clipboardService;
  final ClipboardRepository historyRepository;
  final PairedDeviceRepository deviceRepository;
  final FileTransferRepository fileTransferRepository;
  final WindowsSettingsService settingsService;
  final WindowsTrayService trayService;
  final WindowsDropService dropService;

  late AppSettings _settings;
  late NexclipWsServer _server;
  late NexclipSyncController _syncController;
  LanDiscoveryBroadcaster? _broadcaster;

  String? _tlsCertPath;
  String? _tlsKeyPath;

  StreamSubscription<ServerRuntimeStatus>? _statusSub;
  StreamSubscription<List<ConnectedClientSession>>? _clientsSub;
  StreamSubscription<PairedDevice>? _authSub;
  StreamSubscription<SyncMessage>? _msgSub;
  StreamSubscription<String>? _clipSub;
  StreamSubscription<FileTransferRecord>? _transferSub;
  StreamSubscription<bool>? _dragStateSub;
  StreamSubscription<List<String>>? _dropSub;

  ServerRuntimeStatus _serverStatus = const ServerRuntimeStatus(
    isRunning: false,
    port: AppSettings.defaultPort,
    localIps: <String>[],
  );
  List<ConnectedClientSession> _connectedClients = <ConnectedClientSession>[];
  List<PairedDevice> _pairedDevices = <PairedDevice>[];
  List<ClipboardItem> _history = <ClipboardItem>[];
  final List<FileTransferRecord> _fileTransfers = <FileTransferRecord>[];
  bool _isDraggingFiles = false;
  String _searchQuery = '';
  String? _statusBanner;
  bool _initialized = false;
  Future<void>? _initFuture;

  WindowsAppState({
    WindowsClipboardService? clipboardService,
    ClipboardRepository? historyRepository,
    PairedDeviceRepository? deviceRepository,
    FileTransferRepository? fileTransferRepository,
    WindowsSettingsService? settingsService,
    WindowsTrayService? trayService,
    WindowsDropService? dropService,
  })  : clipboardService = clipboardService ?? WindowsClipboardService(),
        historyRepository = historyRepository ?? WindowsSqliteRepository(),
        deviceRepository = deviceRepository ??
            (historyRepository is PairedDeviceRepository
                ? historyRepository as PairedDeviceRepository
                : WindowsSqliteRepository()),
        fileTransferRepository = fileTransferRepository ??
            (historyRepository is FileTransferRepository
                ? historyRepository as FileTransferRepository
                : WindowsSqliteRepository()),
        settingsService = settingsService ?? WindowsSettingsService(),
        trayService = trayService ?? WindowsTrayService(),
        dropService = dropService ?? WindowsDropService() {
    _settings = const AppSettings(
      deviceId: 'win-boot',
      deviceName: 'Windows Laptop',
    );
  }

  bool get initialized => _initialized;
  AppSettings get settings => _settings;
  ServerRuntimeStatus get serverStatus => _serverStatus;
  List<ConnectedClientSession> get connectedClients => _connectedClients;
  List<PairedDevice> get pairedDevices => _pairedDevices;
  List<ClipboardItem> get history => _history;
  List<FileTransferRecord> get fileTransfers =>
      List<FileTransferRecord>.unmodifiable(_fileTransfers);
  bool get isDraggingFiles => _isDraggingFiles;
  String get searchQuery => _searchQuery;
  String? get statusBanner => _statusBanner;
  String get pairingToken => _initialized ? _server.pairingToken : '';
  DateTime? get lastSyncTime => _initialized ? _syncController.lastSyncTime : null;
  String? get tlsCertPath => _tlsCertPath;
  String? get tlsKeyPath => _tlsKeyPath;

  Future<void> initialize({
    bool autoStartServer = true,
    bool startClipboardMonitor = true,
  }) {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _doInitialize(
      autoStartServer: autoStartServer,
      startClipboardMonitor: startClipboardMonitor,
    );
  }

  Future<void> _doInitialize({
    required bool autoStartServer,
    required bool startClipboardMonitor,
  }) async {
    final loaded = await settingsService.loadSettings();
    _settings = loaded.$1;
    final token = loaded.$2;
    _tlsCertPath = loaded.$3;
    _tlsKeyPath = loaded.$4;

    _server = NexclipWsServer(
      serverDeviceId: _settings.deviceId,
      serverDeviceName: _settings.deviceName,
      initialPairingToken: token,
      customAuthValidator: _validateExistingDeviceToken,
      incomingFilesDirectory: await _resolveIncomingFilesDirectory(),
    );

    _transferSub = _server.fileTransferStream.listen((record) {
      final shouldPersist = record.status == FileTransferStatus.completed ||
          record.status == FileTransferStatus.failed ||
          record.status == FileTransferStatus.pending;
      _upsertTransfer(record, persist: shouldPersist);
      if (record.status == FileTransferStatus.completed &&
          record.direction == ClipboardDirection.incoming) {
        _statusBanner =
            'Received file "${record.fileName}" (${FileTransferRecord.formatBytes(record.byteLength)})';
        if (_settings.enableNotifications) {
          unawaited(
            trayService.showNotification(
              'NEXCLIP • File Received',
              '${record.fileName} (${FileTransferRecord.formatBytes(record.byteLength)}) from ${record.peerDeviceName}',
            ),
          );
        }
        notifyListeners();
      }
    });

    _syncController = NexclipSyncController(
      clipboardAdapter: clipboardService,
      historyRepository: historyRepository,
      initialSettings: _settings,
      sendOutboundMessage: (msg) async {
        final delivered = await _server.broadcast(msg);
        return delivered > 0;
      },
      onIncomingApplied: (item) {
        unawaited(_refreshHistory());
        if (_settings.enableNotifications) {
          unawaited(
            trayService.showNotification(
              'NEXCLIP • From ${item.sourceDeviceName}',
              (_settings.maskSensitiveContent || item.isSensitive)
                  ? 'Protected text copied to Windows clipboard.'
                  : _truncate(item.content, 90),
            ),
          );
        }
        notifyListeners();
      },
      onSyncSkipped: (reason) {
        _statusBanner = reason;
        notifyListeners();
      },
    );

    _statusSub = _server.statusStream.listen((status) {
      _serverStatus = status;
      notifyListeners();
    });

    _clientsSub = _server.connectedClientsStream.listen((clients) {
      _connectedClients = clients;
      notifyListeners();
    });

    _authSub = _server.onDeviceAuthenticated.listen((device) async {
      await deviceRepository.upsertDevice(device);
      _pairedDevices = await deviceRepository.getAllDevices(includeRevoked: true);
      if (_settings.enableNotifications) {
        unawaited(
          trayService.showNotification(
            'NEXCLIP • Device Connected',
            '${device.deviceName} (${device.host ?? ''}) connected.',
          ),
        );
      }
      notifyListeners();
    });

    _msgSub = _server.messages.listen((msg) {
      unawaited(_syncController.handleIncomingMessage(msg));
    });

    _clipSub = clipboardService.clipboardChanges.listen((text) {
      unawaited(_handleLocalClipboardChanged(text));
    });

    dropService.initialize();
    _dragStateSub = dropService.dragStateStream.listen((dragging) {
      if (_isDraggingFiles != dragging) {
        _isDraggingFiles = dragging;
        notifyListeners();
      }
    });
    _dropSub = dropService.droppedFilesStream.listen((paths) {
      _isDraggingFiles = false;
      unawaited(handleDroppedPaths(paths));
    });

    _pairedDevices = await deviceRepository.getAllDevices(includeRevoked: true);
    for (final dev in _pairedDevices.where((d) => d.isRevoked)) {
      unawaited(_server.revokeDevice(dev.deviceId));
    }

    await _refreshHistory();
    await trayService.setMinimizeToTray(_settings.minimizeToTray);

    final initialClip = await clipboardService.readText();
    if (initialClip != null && initialClip.isNotEmpty) {
      _syncController.syncGuard.primeLocalClipboard(initialClip);
    }

    _initialized = true;
    notifyListeners();

    if (startClipboardMonitor) {
      clipboardService.startMonitoring();
    }

    if (autoStartServer) {
      await startServer();
    } else {
      await _server.refreshLocalIps();
    }
  }

  Future<bool> _validateExistingDeviceToken(
    String token,
    String deviceId,
    String deviceName,
    DevicePlatform platform,
  ) async {
    final existing = await deviceRepository.getDeviceById(deviceId);
    if (existing == null || existing.isRevoked) return false;
    return SecurityService.constantTimeEquals(token, existing.authToken);
  }

  Future<void> _handleLocalClipboardChanged(String text) async {
    final item = await _syncController.sendClipboardText(
      text: text,
      platformName: 'windows',
      isManual: false,
    );
    if (item != null) {
      await _refreshHistory();
      notifyListeners();
    }
  }

  Future<void> startServer({InternetAddress? bindAddress}) async {
    TlsConfig? tls;
    if (_settings.useTls &&
        _tlsCertPath != null &&
        _tlsCertPath!.isNotEmpty &&
        _tlsKeyPath != null &&
        _tlsKeyPath!.isNotEmpty) {
      tls = TlsConfig(
        certificatePemPath: _tlsCertPath!,
        privateKeyPemPath: _tlsKeyPath!,
      );
    }

    try {
      _serverStatus = await _server.start(
        port: _settings.serverPort,
        tlsConfig: tls,
        bindAddress: bindAddress,
      );
      _statusBanner = null;
      await _broadcaster?.stop();
      _broadcaster = LanDiscoveryBroadcaster(
        serverId: _settings.deviceId,
        serverName: _settings.deviceName,
        serverPort: _serverStatus.port,
        discoveryPort: _settings.discoveryPort,
        tlsEnabled: _serverStatus.tlsEnabled,
      );
      await _broadcaster!.start();
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('10048') || msg.contains('Address already in use')) {
        _statusBanner =
            'Port ${_settings.serverPort} is already in use by another process. Close the other NEXCLIP instance or change Port in Settings.';
      } else {
        _statusBanner = 'Server start failed: $e';
      }
    }
    notifyListeners();
  }

  Future<void> stopServer() async {
    await _broadcaster?.stop();
    await _server.stop();
    notifyListeners();
  }

  Future<void> refreshIps() async {
    await _server.refreshLocalIps();
    notifyListeners();
  }

  PairingPayload? buildPairingPayload() {
    if (!_initialized || _serverStatus.localIps.isEmpty) return null;
    return PairingPayload(
      host: _serverStatus.localIps.first,
      port: _serverStatus.port,
      token: _server.pairingToken,
      serverId: _settings.deviceId,
      serverName: _settings.deviceName,
      tls: _serverStatus.tlsEnabled,
    );
  }

  Future<void> rotatePairingToken() async {
    final nextToken = _server.rotatePairingToken();
    await settingsService.saveSettings(_settings, pairingToken: nextToken);
    _statusBanner = 'Pairing token rotated. Scan the updated QR code.';
    notifyListeners();
  }

  Future<bool> sendTextToClients(String text, {bool isManual = true}) async {
    if (!_server.isRunning || _server.connectedClients.isEmpty) {
      _statusBanner = 'No connected Android devices to receive text.';
      notifyListeners();
      return false;
    }
    final item = await _syncController.sendClipboardText(
      text: text,
      platformName: 'windows',
      isManual: isManual,
    );
    if (item != null) {
      _statusBanner =
          'Sent to ${_server.connectedClients.length} connected device(s).';
      await _refreshHistory();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> sendCurrentClipboard() async {
    final text = await clipboardService.readText();
    if (text == null || text.trim().isEmpty) {
      _statusBanner = 'Windows clipboard has no text right now.';
      notifyListeners();
      return false;
    }
    return sendTextToClients(text, isManual: true);
  }

  Future<void> handleDroppedPaths(List<String> paths) async {
    var skippedFolders = 0;
    for (final rawPath in paths) {
      if (FileSystemEntity.isDirectorySync(rawPath)) {
        skippedFolders++;
        continue;
      }
      final file = File(rawPath);
      if (await file.exists()) {
        await shareFile(file);
      }
    }
    if (skippedFolders > 0 && paths.length == skippedFolders) {
      _statusBanner = 'Folders cannot be dropped directly — drop individual files (up to 2 GB each).';
      notifyListeners();
    }
  }

  Future<bool> shareFile(File file) async {
    if (!_server.isRunning || _server.connectedClients.isEmpty) {
      _statusBanner = 'Connect an Android device before sharing files.';
      notifyListeners();
      return false;
    }

    final byteLength = await file.length();
    if (byteLength > nexclipMaxFileSizeBytes) {
      _statusBanner = 'File exceeds the 2 GB transfer limit.';
      notifyListeners();
      return false;
    }

    try {
      final record = await _server.registerHostedFile(file);
      final offer = SyncMessage.create(
        type: SyncMessageType.futureTransfer,
        deviceId: _settings.deviceId,
        deviceName: _settings.deviceName,
        platform: 'windows',
        content: record.fileName,
        metadata: <String, dynamic>{
          'action': 'file_offer',
          'transferId': record.transferId,
          'fileName': record.fileName,
          'byteLength': record.byteLength,
          'transferToken': record.transferToken,
        },
      );
      final delivered = await _server.broadcast(offer);
      _statusBanner = delivered > 0
          ? 'Sharing "${record.fileName}" (${FileTransferRecord.formatBytes(record.byteLength)}) to $delivered device(s).'
          : 'No active Android device received the file offer.';
      notifyListeners();
      return delivered > 0;
    } catch (e) {
      _statusBanner = 'Unable to share file: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> openSharedFile(String filePath) async {
    if (!Platform.isWindows) return;
    await Process.start('cmd', ['/c', 'start', '', filePath]);
  }

  Future<void> revealInExplorer(String filePath) async {
    if (!Platform.isWindows) return;
    await Process.start('explorer.exe', ['/select,$filePath']);
  }

  /// Streams a copy of the file into any user-selected folder on Windows.
  Future<String?> saveFileToSystemFolder(FileTransferRecord record) async {
    final sourcePath = record.localPath;
    if (sourcePath == null || !await File(sourcePath).exists()) {
      _statusBanner = 'Source file is no longer available on disk.';
      notifyListeners();
      return null;
    }

    final dirPath = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose system folder to save "${record.fileName}"',
    );
    if (dirPath == null || dirPath.isEmpty) return null;

    final destFile = File(p.join(dirPath, record.fileName));
    final partFile = File('${destFile.path}.part');
    try {
      final sink = partFile.openWrite();
      await sink.addStream(File(sourcePath).openRead());
      await sink.flush();
      await sink.close();
      if (await destFile.exists()) await destFile.delete();
      await partFile.rename(destFile.path);

      _upsertTransfer(
        record.copyWith(exportedPath: destFile.path),
        persist: true,
      );
      _statusBanner = 'Saved "${record.fileName}" to ${destFile.path}';
      notifyListeners();
      return destFile.path;
    } catch (e) {
      if (await partFile.exists()) await partFile.delete();
      _statusBanner = 'Failed to save file: $e';
      notifyListeners();
      return null;
    }
  }

  Future<void> deleteFileTransfer(String transferId) async {
    _fileTransfers.removeWhere((t) => t.transferId == transferId);
    await fileTransferRepository.deleteTransfer(transferId);
    notifyListeners();
  }

  Future<Directory> _resolveIncomingFilesDirectory() async {
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        final dir = Directory(p.join(downloads.path, 'NEXCLIP'));
        await dir.create(recursive: true);
        return dir;
      }
    } catch (_) {}
    final fallback = Directory(p.join(Directory.systemTemp.path, 'NEXCLIP_Files'));
    await fallback.create(recursive: true);
    return fallback;
  }

  void _upsertTransfer(FileTransferRecord next, {bool persist = false}) {
    final idx =
        _fileTransfers.indexWhere((t) => t.transferId == next.transferId);
    if (idx == -1) {
      _fileTransfers.insert(0, next);
      if (_fileTransfers.length > 100) {
        _fileTransfers.removeLast();
      }
    } else {
      _fileTransfers[idx] = next;
    }
    if (persist && _settings.enableHistory) {
      unawaited(
        fileTransferRepository.upsertTransfer(
          next,
          maxItems: _settings.maxHistoryItems,
        ),
      );
    }
    notifyListeners();
  }

  Future<void> copyToWindowsClipboard(String text) async {
    _syncController.syncGuard.recordRemoteWrite(text);
    await clipboardService.writeText(text);
    _statusBanner = 'Copied to Windows clipboard (ready for Ctrl + V).';
    notifyListeners();
  }

  Future<String?> runCopyPasteSelfTest(String sample) async {
    _syncController.syncGuard.recordRemoteWrite(sample);
    await clipboardService.writeText(sample);
    final readBack = await clipboardService.readText();
    return readBack;
  }

  Future<void> disconnectClient(String deviceId) async {
    await _server.disconnectDevice(deviceId);
    notifyListeners();
  }

  Future<void> revokePairedDevice(String deviceId) async {
    await _server.revokeDevice(deviceId);
    await deviceRepository.revokeDevice(deviceId);
    _pairedDevices = await deviceRepository.getAllDevices(includeRevoked: true);
    _statusBanner = 'Revoked device access ($deviceId).';
    notifyListeners();
  }

  Future<void> removePairedDevice(String deviceId) async {
    await _server.disconnectDevice(deviceId);
    await deviceRepository.removeDevice(deviceId);
    _pairedDevices = await deviceRepository.getAllDevices(includeRevoked: true);
    notifyListeners();
  }

  Future<void> deleteHistoryItem(String id) async {
    await historyRepository.deleteItem(id);
    await _refreshHistory();
    notifyListeners();
  }

  Future<void> togglePinHistoryItem(ClipboardItem item) async {
    await historyRepository.togglePin(item.id, !item.pinned);
    await _refreshHistory();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await historyRepository.clearAll();
    await fileTransferRepository.clearTransfers();
    _fileTransfers.clear();
    await _refreshHistory();
    _statusBanner = 'Windows clipboard and file history cleared.';
    notifyListeners();
  }

  Future<void> setSearchQuery(String query) async {
    _searchQuery = query;
    await _refreshHistory();
    notifyListeners();
  }

  Future<void> updateSettings(
    AppSettings next, {
    String? tlsCertPath,
    String? tlsKeyPath,
    bool restartServerIfPortChanged = true,
  }) async {
    final portChanged = next.serverPort != _settings.serverPort ||
        next.useTls != _settings.useTls;
    final trayChanged = next.minimizeToTray != _settings.minimizeToTray;
    final startupChanged = next.startWithWindows != _settings.startWithWindows;

    _settings = next;
    if (tlsCertPath != null) _tlsCertPath = tlsCertPath;
    if (tlsKeyPath != null) _tlsKeyPath = tlsKeyPath;

    _syncController.updateSettings(next);
    await settingsService.saveSettings(
      next,
      tlsCertPath: _tlsCertPath,
      tlsKeyPath: _tlsKeyPath,
    );

    if (trayChanged) {
      await trayService.setMinimizeToTray(next.minimizeToTray);
    }
    if (startupChanged) {
      await settingsService.setStartWithWindows(next.startWithWindows);
    }
    if (restartServerIfPortChanged && portChanged && _server.isRunning) {
      await startServer();
    }

    notifyListeners();
  }

  void clearBanner() {
    _statusBanner = null;
    notifyListeners();
  }

  Future<void> _refreshHistory() async {
    _history = await historyRepository.getHistory(
      query: _searchQuery,
      limit: _settings.maxHistoryItems,
    );
    final savedTransfers = await fileTransferRepository.getTransfers(
      query: _searchQuery,
      limit: _settings.maxHistoryItems,
    );
    final activeIds = _fileTransfers
        .where((t) => t.status == FileTransferStatus.transferring)
        .map((t) => t.transferId)
        .toSet();
    final merged = <FileTransferRecord>[
      ..._fileTransfers.where((t) => activeIds.contains(t.transferId)),
      ...savedTransfers.where((t) => !activeIds.contains(t.transferId)),
    ];
    _fileTransfers
      ..clear()
      ..addAll(merged);
  }

  String _truncate(String s, int max) {
    if (s.length <= max) return s;
    return '${s.substring(0, max)}...';
  }

  @override
  void dispose() {
    unawaited(_statusSub?.cancel());
    unawaited(_clientsSub?.cancel());
    unawaited(_authSub?.cancel());
    unawaited(_msgSub?.cancel());
    unawaited(_clipSub?.cancel());
    unawaited(_transferSub?.cancel());
    unawaited(_dragStateSub?.cancel());
    unawaited(_dropSub?.cancel());
    unawaited(_broadcaster?.stop());
    unawaited(_server.dispose());
    unawaited(clipboardService.dispose());
    unawaited(dropService.dispose());
    super.dispose();
  }
}
