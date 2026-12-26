import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/android_clipboard_service.dart';
import '../services/android_notification_service.dart';
import '../services/android_settings_service.dart';
import '../services/android_sqlite_repository.dart';

/// Central application state coordinator for the NEXCLIP Android app.
class AndroidAppState extends ChangeNotifier with WidgetsBindingObserver {
  static const MethodChannel _filesChannel = MethodChannel('com.nexclip/files');

  final AndroidClipboardService clipboardService;
  final ClipboardRepository historyRepository;
  final PairedDeviceRepository deviceRepository;
  final FileTransferRepository fileTransferRepository;
  final AndroidSettingsService settingsService;
  final AndroidNotificationService notificationService;

  late AppSettings _settings;
  late NexclipWsClient _wsClient;
  late NexclipSyncController _syncController;
  final LanDiscoveryListener _discoveryListener = LanDiscoveryListener();

  StreamSubscription<NexclipConnectionState>? _stateSub;
  StreamSubscription<SyncMessage>? _messageSub;
  StreamSubscription<String>? _clipboardSub;
  StreamSubscription<List<DiscoveredDevice>>? _discoverySub;

  NexclipConnectionState _connectionState = NexclipConnectionState.disconnected;
  List<ClipboardItem> _history = <ClipboardItem>[];
  List<PairedDevice> _pairedDevices = <PairedDevice>[];
  List<DiscoveredDevice> _discoveredDevices = <DiscoveredDevice>[];
  final List<FileTransferRecord> _fileTransfers = <FileTransferRecord>[];
  PairedDevice? _activeDevice;
  String _searchQuery = '';
  String? _statusBanner;
  bool _initialized = false;
  Future<void>? _initFuture;

  AndroidAppState({
    AndroidClipboardService? clipboardService,
    ClipboardRepository? historyRepository,
    PairedDeviceRepository? deviceRepository,
    FileTransferRepository? fileTransferRepository,
    AndroidSettingsService? settingsService,
    AndroidNotificationService? notificationService,
  })  : clipboardService = clipboardService ?? AndroidClipboardService(),
        historyRepository = historyRepository ?? AndroidSqliteRepository(),
        deviceRepository = deviceRepository ??
            (historyRepository is PairedDeviceRepository
                ? historyRepository as PairedDeviceRepository
                : AndroidSqliteRepository()),
        fileTransferRepository = fileTransferRepository ??
            (historyRepository is FileTransferRepository
                ? historyRepository as FileTransferRepository
                : AndroidSqliteRepository()),
        settingsService = settingsService ?? AndroidSettingsService(),
        notificationService =
            notificationService ?? AndroidNotificationService() {
    _settings = const AppSettings(
      deviceId: 'android-boot',
      deviceName: 'Android Device',
    );
  }

  bool get initialized => _initialized;
  AppSettings get settings => _settings;
  NexclipConnectionState get connectionState => _connectionState;
  List<ClipboardItem> get history => _history;
  List<PairedDevice> get pairedDevices => _pairedDevices;
  List<DiscoveredDevice> get discoveredDevices => _discoveredDevices;
  List<FileTransferRecord> get fileTransfers =>
      List<FileTransferRecord>.unmodifiable(_fileTransfers);
  PairedDevice? get activeDevice => _activeDevice;
  DateTime? get lastSyncTime => _initialized ? _syncController.lastSyncTime : null;
  String get searchQuery => _searchQuery;
  String? get statusBanner => _statusBanner;
  String? get lastConnectionError => _initialized ? _wsClient.lastError : null;

  Future<void> initialize({bool startNetworking = true}) {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _doInitialize(startNetworking: startNetworking);
  }

  Future<void> _doInitialize({required bool startNetworking}) async {
    if (_initialized) return;

    WidgetsBinding.instance.addObserver(this);
    _settings = await settingsService.loadSettings();

    _wsClient = NexclipWsClient(
      deviceId: _settings.deviceId,
      deviceName: _settings.deviceName,
      platform: 'android',
    );

    _syncController = NexclipSyncController(
      clipboardAdapter: clipboardService,
      historyRepository: historyRepository,
      initialSettings: _settings,
      sendOutboundMessage: (msg) async => _wsClient.sendMessage(msg),
      onIncomingApplied: (item) {
        unawaited(_refreshHistory());
        if (_settings.enableNotifications) {
          unawaited(
            notificationService.showIncomingSyncNotification(
              sourceDeviceName: item.sourceDeviceName,
              preview: item.content,
              maskContent: _settings.maskSensitiveContent || item.isSensitive,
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

    _stateSub = _wsClient.stateStream.listen((state) {
      _connectionState = state;
      notifyListeners();
    });

    _messageSub = _wsClient.messages.listen((msg) {
      if (msg.type == SyncMessageType.futureTransfer &&
          msg.metadata?['action'] == 'file_offer') {
        unawaited(_handleIncomingFileOffer(msg));
        return;
      }
      unawaited(_syncController.handleIncomingMessage(msg));
    });

    _clipboardSub = clipboardService.clipboardChanges.listen((text) {
      if (_wsClient.isConnected) {
        unawaited(_handleForegroundClipboardObservation(text));
      }
    });

    _discoverySub = _discoveryListener.devicesStream.listen((devices) {
      _discoveredDevices = devices;
      notifyListeners();
    });

    _pairedDevices = await deviceRepository.getAllDevices();
    await _refreshHistory();
    await clipboardService.startListening();

    // Prime current clipboard so pre-existing clipboard isn't auto-sent on boot.
    final currentClip = await clipboardService.readText();
    if (currentClip != null && currentClip.isNotEmpty) {
      _syncController.syncGuard.primeLocalClipboard(currentClip);
    }

    _initialized = true;
    notifyListeners();

    if (startNetworking) {
      await _discoveryListener.start();
      await notificationService.initialize(onOpenFile: openTransferFile);
      if (_settings.enableNotifications) {
        unawaited(notificationService.requestPermissionIfNeeded());
      }

      final lastId = await settingsService.getLastConnectedDeviceId();
      if (lastId != null && _settings.autoReconnect) {
        final target = _pairedDevices.where((d) => d.deviceId == lastId).firstOrNull;
        if (target != null && target.host != null && target.port != null) {
          unawaited(connectToDevice(target));
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_initialized) return;
    if (state == AppLifecycleState.resumed) {
      // Android 10+ allows clipboard reads once the app regains window focus.
      unawaited(_syncFocusedClipboardIfPermitted());
    }
  }

  Future<void> _syncFocusedClipboardIfPermitted() async {
    if (!_wsClient.isConnected) return;
    if (!_settings.autoSync || _settings.manualSyncOnly) return;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final text = await clipboardService.readText();
    if (text != null && text.isNotEmpty) {
      await _handleForegroundClipboardObservation(text);
    }
  }

  Future<void> _handleForegroundClipboardObservation(String text) async {
    final sentItem = await _syncController.sendClipboardText(
      text: text,
      platformName: 'android',
      isManual: false,
    );
    if (sentItem != null) {
      await _refreshHistory();
      notifyListeners();
    }
  }

  Future<void> pairAndConnectFromQr(String qrRaw) async {
    final payload = PairingPayload.fromQrString(qrRaw);
    final device = PairedDevice(
      deviceId: payload.serverId,
      deviceName: payload.serverName,
      platform: DevicePlatform.windows,
      authToken: payload.token,
      host: payload.host,
      port: payload.port,
      pairedAt: DateTime.now().toUtc(),
      lastSeenAt: DateTime.now().toUtc(),
      useTls: payload.tls,
      tlsFingerprint: payload.tlsFingerprint,
    );
    await deviceRepository.upsertDevice(device);
    _pairedDevices = await deviceRepository.getAllDevices();
    await connectToDevice(device);
  }

  Future<void> addManualDevice({
    required String host,
    required int port,
    required String token,
    String? name,
    bool useTls = false,
  }) async {
    final trimmedHost = host.trim();
    final trimmedToken = token.trim();
    final device = PairedDevice(
      deviceId: 'win-${trimmedHost.replaceAll('.', '-')}-$port',
      deviceName: (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : 'Windows ($trimmedHost)',
      platform: DevicePlatform.windows,
      authToken: trimmedToken,
      host: trimmedHost,
      port: port,
      pairedAt: DateTime.now().toUtc(),
      lastSeenAt: DateTime.now().toUtc(),
      useTls: useTls,
    );
    await deviceRepository.upsertDevice(device);
    _pairedDevices = await deviceRepository.getAllDevices();
    await connectToDevice(device);
  }

  Future<void> connectToDevice(PairedDevice device) async {
    final host = device.host;
    final port = device.port ?? _settings.serverPort;
    if (host == null || host.isEmpty) {
      _statusBanner = 'Missing host IP address for ${device.deviceName}';
      notifyListeners();
      return;
    }

    _activeDevice = device;
    _statusBanner = null;
    await settingsService.setLastConnectedDeviceId(device.deviceId);
    notifyListeners();

    await _wsClient.connect(
      host: host,
      port: port,
      token: device.authToken,
      useTls: device.useTls || _settings.useTls,
      expectedTlsFingerprint: device.tlsFingerprint,
      autoReconnect: _settings.autoReconnect,
      reconnectDelay: Duration(seconds: _settings.reconnectIntervalSeconds),
    );
  }

  Future<void> disconnect() async {
    await _wsClient.disconnect();
    _statusBanner = 'Disconnected from host.';
    notifyListeners();
  }

  Future<void> removePairedDevice(String deviceId) async {
    if (_activeDevice?.deviceId == deviceId) {
      await _wsClient.disconnect();
      _activeDevice = null;
      await settingsService.setLastConnectedDeviceId(null);
    }
    await deviceRepository.removeDevice(deviceId);
    _pairedDevices = await deviceRepository.getAllDevices();
    notifyListeners();
  }

  Future<bool> sendCurrentClipboardManually() async {
    if (!_wsClient.isConnected) {
      _statusBanner = 'Connect to your Windows laptop before sending.';
      notifyListeners();
      return false;
    }
    final text = await clipboardService.readText();
    if (text == null || text.trim().isEmpty) {
      _statusBanner = 'Android clipboard is empty or restricted while unfocused.';
      notifyListeners();
      return false;
    }
    return sendCustomText(text);
  }

  Future<bool> sendCustomText(String text) async {
    if (!_wsClient.isConnected) {
      _statusBanner = 'Not connected to any Windows host.';
      notifyListeners();
      return false;
    }
    final item = await _syncController.sendClipboardText(
      text: text,
      platformName: 'android',
      isManual: true,
    );
    if (item != null) {
      _statusBanner = 'Sent to ${_activeDevice?.deviceName ?? 'Windows'}';
      await _refreshHistory();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> sendFile(File file) async {
    final active = _activeDevice;
    if (!_wsClient.isConnected || active == null || active.host == null) {
      _statusBanner = 'Connect to your Windows laptop before sharing files.';
      notifyListeners();
      return false;
    }

    final byteLength = await file.length();
    if (byteLength > nexclipMaxFileSizeBytes) {
      _statusBanner = 'File exceeds the 2 GB transfer limit.';
      notifyListeners();
      return false;
    }

    final transferId = SecurityService.generateDeviceId('xfer');
    final fileName = p.basename(file.path);
    var record = FileTransferRecord(
      transferId: transferId,
      fileName: fileName,
      byteLength: byteLength,
      bytesTransferred: 0,
      direction: ClipboardDirection.outgoing,
      status: FileTransferStatus.transferring,
      peerDeviceId: active.deviceId,
      peerDeviceName: active.deviceName,
      localPath: file.path,
      createdAt: DateTime.now().toUtc(),
    );
    _upsertTransfer(record);

    try {
      await NexclipFileTransferClient.uploadFile(
        host: active.host!,
        port: active.port ?? _settings.serverPort,
        token: active.authToken,
        deviceId: _settings.deviceId,
        deviceName: _settings.deviceName,
        transferId: transferId,
        file: file,
        useTls: active.useTls || _settings.useTls,
        expectedTlsFingerprint: active.tlsFingerprint,
        onProgress: (sent, total) {
          _upsertTransfer(
            record.copyWith(
              bytesTransferred: sent,
              status: FileTransferStatus.transferring,
            ),
          );
        },
      );
      _upsertTransfer(
        record.copyWith(
          bytesTransferred: byteLength,
          status: FileTransferStatus.completed,
        ),
        persist: true,
      );
      _statusBanner = 'Sent file "$fileName" to ${active.deviceName}.';
      notifyListeners();
      return true;
    } catch (e) {
      _upsertTransfer(
        record.copyWith(
          status: FileTransferStatus.failed,
          errorMessage: e.toString(),
        ),
        persist: true,
      );
      _statusBanner = 'File upload failed: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> _handleIncomingFileOffer(SyncMessage msg) async {
    final active = _activeDevice;
    final meta = msg.metadata;
    if (active == null || active.host == null || meta == null) return;

    final transferId = meta['transferId']?.toString() ?? msg.id;
    final fileName =
        meta['fileName']?.toString() ?? msg.content.ifEmptyFallback('file.bin');
    final byteLength = meta['byteLength'] is int
        ? meta['byteLength'] as int
        : int.tryParse(meta['byteLength']?.toString() ?? '') ?? 0;
    final transferToken = meta['transferToken']?.toString() ?? active.authToken;

    if (byteLength > nexclipMaxFileSizeBytes) {
      _statusBanner = 'Skipped "$fileName": exceeds 2 GB limit.';
      notifyListeners();
      return;
    }

    final saveRoot = await _resolveAndroidFilesDirectory();
    final safeName = p.basename(fileName).replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    final destPath = p.join(saveRoot.path, safeName);

    var record = FileTransferRecord(
      transferId: transferId,
      fileName: safeName,
      byteLength: byteLength,
      bytesTransferred: 0,
      direction: ClipboardDirection.incoming,
      status: FileTransferStatus.transferring,
      peerDeviceId: msg.deviceId,
      peerDeviceName: msg.deviceName ?? active.deviceName,
      localPath: destPath,
      transferToken: transferToken,
      createdAt: DateTime.now().toUtc(),
    );
    _upsertTransfer(record);
    if (_settings.enableNotifications) {
      unawaited(
        notificationService.showDownloadProgressNotification(
          transferId: transferId,
          fileName: safeName,
          sourceDeviceName: record.peerDeviceName,
          bytesReceived: 0,
          totalBytes: byteLength,
        ),
      );
    }

    var lastNotifAt = DateTime.fromMillisecondsSinceEpoch(0);
    var lastNotifPct = -1;

    try {
      final saved = await NexclipFileTransferClient.downloadFile(
        host: active.host!,
        port: active.port ?? _settings.serverPort,
        token: transferToken,
        transferId: transferId,
        destinationPath: destPath,
        expectedBytes: byteLength,
        useTls: active.useTls || _settings.useTls,
        expectedTlsFingerprint: active.tlsFingerprint,
        onProgress: (received, total) {
          _upsertTransfer(
            record.copyWith(
              bytesTransferred: received,
              status: FileTransferStatus.transferring,
            ),
          );
          if (_settings.enableNotifications) {
            final now = DateTime.now();
            final pct = total > 0 ? ((received / total) * 100).round() : 0;
            if (pct - lastNotifPct >= 2 ||
                now.difference(lastNotifAt).inMilliseconds >= 500) {
              lastNotifAt = now;
              lastNotifPct = pct;
              unawaited(
                notificationService.showDownloadProgressNotification(
                  transferId: transferId,
                  fileName: safeName,
                  sourceDeviceName: record.peerDeviceName,
                  bytesReceived: received,
                  totalBytes: total,
                ),
              );
            }
          }
        },
      );
      var completed = record.copyWith(
        bytesTransferred: byteLength > 0 ? byteLength : await saved.length(),
        status: FileTransferStatus.completed,
        localPath: saved.path,
      );
      try {
        final publicPath = await _filesChannel.invokeMethod<String>(
          'saveToDownloads',
          <String, String>{
            'sourcePath': saved.path,
            'fileName': safeName,
          },
        );
        if (publicPath != null && publicPath.isNotEmpty) {
          completed = completed.copyWith(exportedPath: publicPath);
        }
      } catch (_) {
        // App-private copy remains available even if public Downloads export is skipped.
      }
      _upsertTransfer(completed, persist: true);
      _statusBanner = completed.exportedPath != null
          ? 'Saved "$safeName" to ${completed.exportedPath}'
          : 'Received file "$safeName" from ${record.peerDeviceName}.';
      if (_settings.enableNotifications) {
        unawaited(
          notificationService.showDownloadCompleteNotification(
            transferId: transferId,
            fileName: safeName,
            sourceDeviceName: record.peerDeviceName,
            totalBytes: completed.byteLength,
            savedLocation: completed.exportedPath ?? completed.localPath ?? '',
            openFilePath: completed.localPath,
          ),
        );
      }
      notifyListeners();
    } catch (e) {
      _upsertTransfer(
        record.copyWith(
          status: FileTransferStatus.failed,
          errorMessage: e.toString(),
        ),
        persist: true,
      );
      if (_settings.enableNotifications) {
        unawaited(
          notificationService.showDownloadFailedNotification(
            transferId: transferId,
            fileName: safeName,
            reason: e.toString(),
          ),
        );
      }
      _statusBanner = 'File download failed: $e';
      notifyListeners();
    }
  }

  Future<Directory> _resolveAndroidFilesDirectory() async {
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        final dir = Directory(p.join(ext.path, 'NEXCLIP_Files'));
        await dir.create(recursive: true);
        return dir;
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'NEXCLIP_Files'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> openTransferFile(String path) async {
    await OpenFilex.open(path);
  }

  /// Exports a local/sent/received file directly into Android Internal Storage (`Download/NEXCLIP/`).
  Future<String?> saveFileToInternalStorage(FileTransferRecord record) async {
    final sourcePath = record.localPath;
    if (sourcePath == null || !await File(sourcePath).exists()) {
      _statusBanner = 'Local file not found on device.';
      notifyListeners();
      return null;
    }
    try {
      final savedLocation = await _filesChannel.invokeMethod<String>(
        'saveToDownloads',
        <String, String>{
          'sourcePath': sourcePath,
          'fileName': record.fileName,
        },
      );
      if (savedLocation != null && savedLocation.isNotEmpty) {
        _upsertTransfer(
          record.copyWith(exportedPath: savedLocation),
          persist: true,
        );
        _statusBanner = 'Saved to Internal Storage: $savedLocation';
        notifyListeners();
      }
      return savedLocation;
    } catch (e) {
      _statusBanner = 'Save to Internal Storage failed: $e';
      notifyListeners();
      return null;
    }
  }

  /// Streams a copy of the file into any user-selected system directory.
  Future<String?> saveFileToPickedFolder(FileTransferRecord record) async {
    final sourcePath = record.localPath;
    if (sourcePath == null || !await File(sourcePath).exists()) {
      _statusBanner = 'Local file not found on device.';
      notifyListeners();
      return null;
    }
    final dirPath = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select folder to save "${record.fileName}"',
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
      _statusBanner = 'Saved to ${destFile.path}';
      notifyListeners();
      return destFile.path;
    } catch (e) {
      if (await partFile.exists()) await partFile.delete();
      _statusBanner = 'Save to folder failed: $e';
      notifyListeners();
      return null;
    }
  }

  Future<void> deleteFileTransfer(String transferId) async {
    _fileTransfers.removeWhere((t) => t.transferId == transferId);
    await fileTransferRepository.deleteTransfer(transferId);
    notifyListeners();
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

  Future<void> copyHistoryItemToLocal(ClipboardItem item) async {
    _syncController.syncGuard.recordRemoteWrite(item.content);
    await clipboardService.writeText(item.content);
    _statusBanner = 'Copied item to Android clipboard.';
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
    _statusBanner = 'Clipboard and file history cleared.';
    notifyListeners();
  }

  Future<void> setSearchQuery(String query) async {
    _searchQuery = query;
    await _refreshHistory();
    notifyListeners();
  }

  Future<void> refreshLanDiscovery() async {
    _discoveryListener.clear();
    await _discoveryListener.start();
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    _syncController.updateSettings(next);
    await settingsService.saveSettings(next);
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
    // Keep any in-flight transfers at the top, followed by persisted records.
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stateSub?.cancel());
    unawaited(_messageSub?.cancel());
    unawaited(_clipboardSub?.cancel());
    unawaited(_discoverySub?.cancel());
    unawaited(_discoveryListener.dispose());
    unawaited(_wsClient.dispose());
    unawaited(clipboardService.dispose());
    super.dispose();
  }
}

extension _StringFallback on String {
  String ifEmptyFallback(String fallback) => trim().isEmpty ? fallback : this;
}
