import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/connection_status.dart';
import '../models/file_transfer_record.dart';
import '../models/paired_device.dart';
import '../models/sync_message.dart';
import '../security/security_service.dart';
import 'network_utils.dart';

/// Connected client session tracked by [NexclipWsServer].
class ConnectedClientSession {
  final String sessionId;
  final String deviceId;
  final String deviceName;
  final DevicePlatform platform;
  final String remoteAddress;
  final DateTime connectedAt;
  final WebSocket socket;

  ConnectedClientSession({
    required this.sessionId,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.remoteAddress,
    required this.connectedAt,
    required this.socket,
  });
}

/// Callback used to verify whether an incoming pairing token or device token is allowed.
typedef AuthValidator = Future<bool> Function(
  String token,
  String deviceId,
  String deviceName,
  DevicePlatform platform,
);

/// Local-network WebSocket server running on the Windows host.
class NexclipWsServer {
  final String serverDeviceId;
  final String serverDeviceName;
  final AuthValidator? customAuthValidator;

  HttpServer? _httpServer;
  int _port = 48755;
  String _pairingToken = '';
  bool _tlsEnabled = false;
  final Set<String> _revokedDeviceIds = <String>{};
  final Map<String, ConnectedClientSession> _clientsByDeviceId =
      <String, ConnectedClientSession>{};
  final Map<String, _HostedFileEntry> _hostedFiles =
      <String, _HostedFileEntry>{};
  Directory? _incomingFilesDirectory;

  final StreamController<SyncMessage> _messageController =
      StreamController<SyncMessage>.broadcast();
  final StreamController<List<ConnectedClientSession>> _clientsController =
      StreamController<List<ConnectedClientSession>>.broadcast();
  final StreamController<PairedDevice> _deviceAuthenticatedController =
      StreamController<PairedDevice>.broadcast();
  final StreamController<ServerRuntimeStatus> _statusController =
      StreamController<ServerRuntimeStatus>.broadcast();
  final StreamController<FileTransferRecord> _fileTransferController =
      StreamController<FileTransferRecord>.broadcast();

  ServerRuntimeStatus _status = const ServerRuntimeStatus(
    isRunning: false,
    port: 48755,
    localIps: <String>[],
  );

  NexclipWsServer({
    required this.serverDeviceId,
    required this.serverDeviceName,
    String? initialPairingToken,
    this.customAuthValidator,
    Directory? incomingFilesDirectory,
  })  : _pairingToken =
            initialPairingToken ?? SecurityService.generatePairingToken(),
        _incomingFilesDirectory = incomingFilesDirectory;

  Stream<SyncMessage> get messages => _messageController.stream;
  Stream<List<ConnectedClientSession>> get connectedClientsStream =>
      _clientsController.stream;
  Stream<PairedDevice> get onDeviceAuthenticated =>
      _deviceAuthenticatedController.stream;
  Stream<ServerRuntimeStatus> get statusStream => _statusController.stream;
  Stream<FileTransferRecord> get fileTransferStream =>
      _fileTransferController.stream;

  void setIncomingFilesDirectory(Directory dir) {
    _incomingFilesDirectory = dir;
  }

  /// Registers a local file (up to 2 GiB) for authenticated HTTP streaming download.
  Future<FileTransferRecord> registerHostedFile(File file) async {
    final byteLength = await file.length();
    if (byteLength > nexclipMaxFileSizeBytes) {
      throw const FormatException(
        'File exceeds the 2 GB (2 GiB) transfer limit.',
      );
    }
    final transferId = SecurityService.generateDeviceId('xfer');
    final transferToken = SecurityService.generatePairingToken(length: 24);
    final fileName = p.basename(file.path);
    final record = FileTransferRecord(
      transferId: transferId,
      fileName: fileName,
      byteLength: byteLength,
      bytesTransferred: 0,
      direction: ClipboardDirection.outgoing,
      status: FileTransferStatus.pending,
      peerDeviceId: serverDeviceId,
      peerDeviceName: serverDeviceName,
      localPath: file.path,
      transferToken: transferToken,
      createdAt: DateTime.now().toUtc(),
    );
    _hostedFiles[transferId] = _HostedFileEntry(
      file: file,
      record: record,
      transferToken: transferToken,
    );
    _emitTransfer(record);
    return record;
  }

  ServerRuntimeStatus get currentStatus => _status;
  String get pairingToken => _pairingToken;
  int get port => _port;
  bool get isRunning => _httpServer != null;
  List<ConnectedClientSession> get connectedClients =>
      List<ConnectedClientSession>.unmodifiable(_clientsByDeviceId.values);

  /// Rotates the active pairing token (used for new QR pairing).
  String rotatePairingToken() {
    _pairingToken = SecurityService.generatePairingToken();
    return _pairingToken;
  }

  /// Replaces the active pairing token explicitly (e.g., loaded from persisted settings).
  void setPairingToken(String token) {
    if (token.isNotEmpty) {
      _pairingToken = token;
    }
  }

  /// Marks [deviceId] as revoked, immediately disconnecting any active session.
  Future<void> revokeDevice(String deviceId) async {
    _revokedDeviceIds.add(deviceId);
    final session = _clientsByDeviceId.remove(deviceId);
    if (session != null) {
      try {
        session.socket.add(
          SyncMessage.create(
            type: SyncMessageType.revoke,
            deviceId: serverDeviceId,
            deviceName: serverDeviceName,
            content: 'Device access revoked by host',
          ).toJsonString(),
        );
        await session.socket.close(WebSocketStatus.policyViolation, 'Revoked');
      } catch (_) {}
      _emitClientsChanged();
    }
  }

  /// Allows a previously revoked [deviceId] to pair again.
  void unrevokeDevice(String deviceId) {
    _revokedDeviceIds.remove(deviceId);
  }

  /// Disconnects a specific client without revoking its pairing.
  Future<void> disconnectDevice(String deviceId) async {
    final session = _clientsByDeviceId.remove(deviceId);
    if (session != null) {
      try {
        await session.socket.close(WebSocketStatus.normalClosure, 'Disconnected');
      } catch (_) {}
      _emitClientsChanged();
    }
  }

  /// Starts listening for authenticated WebSocket connections on [port].
  Future<ServerRuntimeStatus> start({
    int port = 48755,
    TlsConfig? tlsConfig,
    InternetAddress? bindAddress,
  }) async {
    await stop();
    _port = port;
    _tlsEnabled = tlsConfig != null;

    final ips = await NetworkUtils.getLocalIpv4Addresses();
    final address = bindAddress ?? InternetAddress.anyIPv4;

    try {
      if (tlsConfig != null) {
        _httpServer = await HttpServer.bindSecure(
          address,
          port,
          tlsConfig.toServerSecurityContext(),
          shared: false,
        );
      } else {
        _httpServer = await HttpServer.bind(address, port, shared: false);
      }
      _port = _httpServer!.port;
      _httpServer!.listen(
        _handleHttpRequest,
        onError: (Object error) {
          _updateStatus(_status.copyWith(lastError: error.toString()));
        },
      );

      _updateStatus(
        ServerRuntimeStatus(
          isRunning: true,
          port: _port,
          localIps: ips,
          tlsEnabled: _tlsEnabled,
          connectedClients: _clientsByDeviceId.length,
        ),
      );
      return _status;
    } catch (e) {
      _httpServer = null;
      _updateStatus(
        ServerRuntimeStatus(
          isRunning: false,
          port: port,
          localIps: ips,
          tlsEnabled: false,
          connectedClients: 0,
          lastError: 'Failed to bind port $port: $e',
        ),
      );
      rethrow;
    }
  }

  /// Stops the server and closes all client sockets.
  Future<void> stop() async {
    final sessions = List<ConnectedClientSession>.from(_clientsByDeviceId.values);
    _clientsByDeviceId.clear();
    for (final session in sessions) {
      try {
        await session.socket.close(WebSocketStatus.goingAway, 'Server stopped');
      } catch (_) {}
    }

    final server = _httpServer;
    _httpServer = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }

    final ips = await NetworkUtils.getLocalIpv4Addresses();
    _updateStatus(
      ServerRuntimeStatus(
        isRunning: false,
        port: _port,
        localIps: ips,
        tlsEnabled: false,
        connectedClients: 0,
      ),
    );
    _emitClientsChanged();
  }

  /// Refreshes local IPv4 list (useful if Wi-Fi reconnects or changes subnet).
  Future<void> refreshLocalIps() async {
    final ips = await NetworkUtils.getLocalIpv4Addresses();
    _updateStatus(_status.copyWith(localIps: ips));
  }

  /// Sends [message] to all connected authenticated clients, optionally skipping [excludeDeviceId].
  Future<int> broadcast(SyncMessage message, {String? excludeDeviceId}) async {
    final encoded = message.toJsonString();
    var delivered = 0;
    final staleIds = <String>[];

    for (final entry in _clientsByDeviceId.entries) {
      if (excludeDeviceId != null && entry.key == excludeDeviceId) {
        continue;
      }
      try {
        entry.value.socket.add(encoded);
        delivered++;
      } catch (_) {
        staleIds.add(entry.key);
      }
    }

    if (staleIds.isNotEmpty) {
      for (final id in staleIds) {
        _clientsByDeviceId.remove(id);
      }
      _emitClientsChanged();
    }
    return delivered;
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      final path = request.uri.path;
      if (request.method == 'POST' && path == '/files/upload') {
        await _handleFileUpload(request);
        return;
      }
      if (request.method == 'GET' && path.startsWith('/files/download/')) {
        final transferId = path.substring('/files/download/'.length);
        await _handleFileDownload(request, transferId);
        return;
      }

      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(<String, dynamic>{
          'service': 'NEXCLIP',
          'serverId': serverDeviceId,
          'serverName': serverDeviceName,
          'protocolVersion': SyncMessage.currentProtocolVersion,
          'maxFileBytes': nexclipMaxFileSizeBytes,
        }));
      await request.response.close();
      return;
    }

    final remoteIp = request.connectionInfo?.remoteAddress.address ?? 'unknown';
    final socket = await WebSocketTransformer.upgrade(request);
    _handleWebSocket(socket, remoteIp);
  }

  Future<bool> _isHttpAuthorized(HttpRequest request) async {
    final token = request.headers.value('X-Nexclip-Token') ?? '';
    final deviceId = request.headers.value('X-Nexclip-Device-Id') ?? '';
    final deviceNameRaw = request.headers.value('X-Nexclip-Device-Name') ?? '';
    final deviceName =
        deviceNameRaw.isNotEmpty ? Uri.decodeComponent(deviceNameRaw) : 'Peer';

    if (token.isEmpty) return false;
    if (deviceId.isNotEmpty && _revokedDeviceIds.contains(deviceId)) {
      return false;
    }
    if (SecurityService.constantTimeEquals(token, _pairingToken)) {
      return true;
    }
    if (customAuthValidator != null && deviceId.isNotEmpty) {
      return await customAuthValidator!(
        token,
        deviceId,
        deviceName,
        DevicePlatform.android,
      );
    }
    return false;
  }

  Future<void> _handleFileUpload(HttpRequest request) async {
    if (!await _isHttpAuthorized(request)) {
      request.response
        ..statusCode = HttpStatus.unauthorized
        ..write('Unauthorized');
      await request.response.close();
      return;
    }

    final contentLength = request.contentLength;
    if (contentLength > nexclipMaxFileSizeBytes) {
      request.response
        ..statusCode = HttpStatus.requestEntityTooLarge
        ..write('File exceeds 2 GB limit');
      await request.response.close();
      return;
    }

    final rawName = request.headers.value('X-Nexclip-File-Name') ?? 'shared.bin';
    final decodedName = Uri.decodeComponent(rawName);
    final safeName = _sanitizeFileName(p.basename(decodedName));
    final transferId = request.headers.value('X-Nexclip-Transfer-Id') ??
        SecurityService.generateDeviceId('xfer');
    final deviceId =
        request.headers.value('X-Nexclip-Device-Id') ?? 'remote-device';
    final rawDevName = request.headers.value('X-Nexclip-Device-Name') ?? '';
    final deviceName =
        rawDevName.isNotEmpty ? Uri.decodeComponent(rawDevName) : 'Android';

    final saveDir = _incomingFilesDirectory ?? Directory.systemTemp;
    await saveDir.create(recursive: true);
    final destFile = await _uniqueDestinationFile(saveDir, safeName);
    final partFile = File('${destFile.path}.part');

    var record = FileTransferRecord(
      transferId: transferId,
      fileName: p.basename(destFile.path),
      byteLength: contentLength > 0 ? contentLength : 0,
      bytesTransferred: 0,
      direction: ClipboardDirection.incoming,
      status: FileTransferStatus.transferring,
      peerDeviceId: deviceId,
      peerDeviceName: deviceName,
      localPath: destFile.path,
      createdAt: DateTime.now().toUtc(),
    );
    _emitTransfer(record);

    final sink = partFile.openWrite();
    var received = 0;
    var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await for (final chunk in request) {
        received += chunk.length;
        if (received > nexclipMaxFileSizeBytes) {
          throw const FormatException('Upload exceeded 2 GB limit');
        }
        sink.add(chunk);
        final now = DateTime.now();
        if (now.difference(lastEmit).inMilliseconds >= 120) {
          lastEmit = now;
          record = record.copyWith(bytesTransferred: received);
          _emitTransfer(record);
        }
      }
      await sink.flush();
      await sink.close();

      await partFile.rename(destFile.path);
      record = FileTransferRecord(
        transferId: transferId,
        fileName: p.basename(destFile.path),
        byteLength: contentLength > 0 ? contentLength : received,
        bytesTransferred: received,
        direction: ClipboardDirection.incoming,
        status: FileTransferStatus.completed,
        peerDeviceId: deviceId,
        peerDeviceName: deviceName,
        localPath: destFile.path,
        createdAt: record.createdAt,
      );
      _emitTransfer(record);

      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(<String, dynamic>{
          'status': 'ok',
          'transferId': transferId,
          'savedAs': p.basename(destFile.path),
          'bytes': received,
        }));
      await request.response.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      if (await partFile.exists()) {
        await partFile.delete();
      }
      _emitTransfer(
        record.copyWith(
          status: FileTransferStatus.failed,
          errorMessage: e.toString(),
        ),
      );
      request.response
        ..statusCode = HttpStatus.badRequest
        ..write('Upload failed: $e');
      await request.response.close();
    }
  }

  Future<void> _handleFileDownload(
    HttpRequest request,
    String transferId,
  ) async {
    final entry = _hostedFiles[transferId];
    if (entry == null || !await entry.file.exists()) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('File transfer not found');
      await request.response.close();
      return;
    }

    final token = request.headers.value('X-Nexclip-Token') ?? '';
    final tokenOk = token.isNotEmpty &&
        (SecurityService.constantTimeEquals(token, entry.transferToken) ||
            await _isHttpAuthorized(request));
    if (!tokenOk) {
      request.response
        ..statusCode = HttpStatus.unauthorized
        ..write('Unauthorized');
      await request.response.close();
      return;
    }

    final length = await entry.file.length();
    var record = entry.record.copyWith(
      status: FileTransferStatus.transferring,
      bytesTransferred: 0,
    );
    _emitTransfer(record);

    request.response.statusCode = HttpStatus.ok;
    request.response.bufferOutput = false;
    request.response.contentLength = length;
    request.response.headers.contentType = ContentType.binary;
    request.response.headers.set(
      'Content-Disposition',
      'attachment; filename="${Uri.encodeComponent(entry.record.fileName)}"',
    );

    var sent = 0;
    var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await for (final chunk in entry.file.openRead()) {
        request.response.add(chunk);
        sent += chunk.length;
        final now = DateTime.now();
        if (sent == length || now.difference(lastEmit).inMilliseconds >= 120) {
          lastEmit = now;
          record = record.copyWith(bytesTransferred: sent);
          _emitTransfer(record);
        }
      }
      await request.response.flush();
      await request.response.close();
      _emitTransfer(
        record.copyWith(
          bytesTransferred: sent,
          status: FileTransferStatus.completed,
        ),
      );
    } catch (e) {
      _emitTransfer(
        record.copyWith(
          status: FileTransferStatus.failed,
          errorMessage: e.toString(),
        ),
      );
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  String _sanitizeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    return cleaned.isEmpty ? 'nexclip_file.bin' : cleaned;
  }

  Future<File> _uniqueDestinationFile(Directory dir, String fileName) async {
    var candidate = File(p.join(dir.path, fileName));
    if (!await candidate.exists()) return candidate;
    final stem = p.basenameWithoutExtension(fileName);
    final ext = p.extension(fileName);
    for (var i = 1; i < 1000; i++) {
      candidate = File(p.join(dir.path, '${stem}_$i$ext'));
      if (!await candidate.exists()) return candidate;
    }
    return File(
      p.join(dir.path, '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext'),
    );
  }

  void _handleWebSocket(WebSocket socket, String remoteAddress) {
    var authenticated = false;
    String? clientDeviceId;

    final authTimeout = Timer(const Duration(seconds: 6), () {
      if (!authenticated) {
        try {
          socket.add(
            SyncMessage.create(
              type: SyncMessageType.authError,
              deviceId: serverDeviceId,
              deviceName: serverDeviceName,
              content: 'Authentication timeout',
            ).toJsonString(),
          );
          socket.close(WebSocketStatus.policyViolation, 'Auth timeout');
        } catch (_) {}
      }
    });

    socket.listen(
      (dynamic raw) async {
        if (raw is! String) return;
        SyncMessage msg;
        try {
          msg = SyncMessage.fromJsonString(raw);
        } catch (_) {
          return;
        }

        if (!authenticated) {
          if (msg.type != SyncMessageType.auth) {
            _rejectUnauthenticated(socket, 'Authentication required');
            authTimeout.cancel();
            return;
          }

          final token = msg.token ?? '';
          final platform = DevicePlatform.fromString(msg.platform);
          final deviceName = msg.deviceName ?? 'Android Device';

          if (_revokedDeviceIds.contains(msg.deviceId)) {
            _rejectUnauthenticated(socket, 'Device access has been revoked');
            authTimeout.cancel();
            return;
          }

          var isAuthorized = token.isNotEmpty &&
              SecurityService.constantTimeEquals(token, _pairingToken);
          if (!isAuthorized && customAuthValidator != null && token.isNotEmpty) {
            isAuthorized = await customAuthValidator!(
              token,
              msg.deviceId,
              deviceName,
              platform,
            );
          }

          if (!isAuthorized) {
            _rejectUnauthenticated(socket, 'Invalid pairing token');
            authTimeout.cancel();
            return;
          }

          authTimeout.cancel();
          authenticated = true;
          clientDeviceId = msg.deviceId;

          // Replace any older socket for the same deviceId cleanly.
          final previous = _clientsByDeviceId.remove(msg.deviceId);
          if (previous != null) {
            try {
              await previous.socket.close(
                WebSocketStatus.normalClosure,
                'Replaced by newer session',
              );
            } catch (_) {}
          }

          final now = DateTime.now().toUtc();
          final session = ConnectedClientSession(
            sessionId: SecurityService.generateDeviceId('sess'),
            deviceId: msg.deviceId,
            deviceName: deviceName,
            platform: platform,
            remoteAddress: remoteAddress,
            connectedAt: now,
            socket: socket,
          );
          _clientsByDeviceId[msg.deviceId] = session;

          socket.add(
            SyncMessage.create(
              type: SyncMessageType.authOk,
              deviceId: serverDeviceId,
              deviceName: serverDeviceName,
              platform: 'windows',
              content: 'Authenticated',
            ).toJsonString(),
          );

          _deviceAuthenticatedController.add(
            PairedDevice(
              deviceId: msg.deviceId,
              deviceName: deviceName,
              platform: platform,
              authToken: token,
              host: remoteAddress,
              port: _port,
              pairedAt: now,
              lastSeenAt: now,
              isConnected: true,
              useTls: _tlsEnabled,
            ),
          );
          _emitClientsChanged();
          return;
        }

        // Authenticated frame handling
        if (msg.type == SyncMessageType.ping) {
          try {
            socket.add(
              SyncMessage.create(
                type: SyncMessageType.pong,
                deviceId: serverDeviceId,
                deviceName: serverDeviceName,
              ).toJsonString(),
            );
          } catch (_) {}
          return;
        }

        if (msg.type == SyncMessageType.clipboard) {
          _messageController.add(msg);
          // Relay to other connected paired mobile devices too (multi-device support).
          unawaited(broadcast(msg, excludeDeviceId: clientDeviceId));
          return;
        }

        _messageController.add(msg);
      },
      onDone: () {
        authTimeout.cancel();
        if (clientDeviceId != null) {
          final current = _clientsByDeviceId[clientDeviceId];
          if (current != null && identical(current.socket, socket)) {
            _clientsByDeviceId.remove(clientDeviceId);
            _emitClientsChanged();
          }
        }
      },
      onError: (_) {
        authTimeout.cancel();
        if (clientDeviceId != null) {
          final current = _clientsByDeviceId[clientDeviceId];
          if (current != null && identical(current.socket, socket)) {
            _clientsByDeviceId.remove(clientDeviceId);
            _emitClientsChanged();
          }
        }
      },
      cancelOnError: true,
    );
  }

  void _rejectUnauthenticated(WebSocket socket, String reason) {
    try {
      socket.add(
        SyncMessage.create(
          type: SyncMessageType.authError,
          deviceId: serverDeviceId,
          deviceName: serverDeviceName,
          content: reason,
        ).toJsonString(),
      );
      socket.close(WebSocketStatus.policyViolation, reason);
    } catch (_) {}
  }

  void _emitClientsChanged() {
    if (!_clientsController.isClosed) {
      _clientsController.add(connectedClients);
    }
    _updateStatus(_status.copyWith(connectedClients: _clientsByDeviceId.length));
  }

  void _updateStatus(ServerRuntimeStatus next) {
    _status = next;
    if (!_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  void _emitTransfer(FileTransferRecord record) {
    if (!_fileTransferController.isClosed) {
      _fileTransferController.add(record);
    }
  }

  Future<void> dispose() async {
    await stop();
    await _messageController.close();
    await _clientsController.close();
    await _deviceAuthenticatedController.close();
    await _statusController.close();
    await _fileTransferController.close();
  }
}

class _HostedFileEntry {
  final File file;
  final FileTransferRecord record;
  final String transferToken;

  const _HostedFileEntry({
    required this.file,
    required this.record,
    required this.transferToken,
  });
}
