import 'dart:async';
import 'dart:io';

import '../models/connection_status.dart';
import '../models/sync_message.dart';
import '../security/security_service.dart';

/// Persistent WebSocket client used by Android (or peer devices) to connect
/// to a NEXCLIP Windows host over local Wi-Fi.
class NexclipWsClient {
  final String deviceId;
  final String deviceName;
  final String platform;

  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;

  String? _host;
  int? _port;
  String? _token;
  bool _useTls = false;
  String? _expectedTlsFingerprint;
  bool _autoReconnect = true;
  Duration _reconnectDelay = const Duration(seconds: 3);
  bool _manualDisconnect = false;
  bool _disposed = false;
  String? _connectedServerId;
  String? _connectedServerName;
  String? _lastError;

  NexclipConnectionState _state = NexclipConnectionState.disconnected;

  final StreamController<NexclipConnectionState> _stateController =
      StreamController<NexclipConnectionState>.broadcast();
  final StreamController<SyncMessage> _messageController =
      StreamController<SyncMessage>.broadcast();

  NexclipWsClient({
    required this.deviceId,
    required this.deviceName,
    this.platform = 'android',
  });

  Stream<NexclipConnectionState> get stateStream => _stateController.stream;
  Stream<SyncMessage> get messages => _messageController.stream;

  NexclipConnectionState get state => _state;
  String? get connectedHost => _host;
  int? get connectedPort => _port;
  String? get connectedServerId => _connectedServerId;
  String? get connectedServerName => _connectedServerName;
  String? get lastError => _lastError;
  bool get isConnected => _state == NexclipConnectionState.connected;

  /// Connects and authenticates with a NEXCLIP host.
  Future<void> connect({
    required String host,
    required int port,
    required String token,
    bool useTls = false,
    String? expectedTlsFingerprint,
    bool autoReconnect = true,
    Duration reconnectDelay = const Duration(seconds: 3),
  }) async {
    if (_disposed) return;
    _manualDisconnect = false;
    _host = host.trim();
    _port = port;
    _token = token.trim();
    _useTls = useTls;
    _expectedTlsFingerprint = expectedTlsFingerprint;
    _autoReconnect = autoReconnect;
    _reconnectDelay = reconnectDelay;
    _lastError = null;

    await _openConnection();
  }

  /// Sends a [SyncMessage] when connected. Returns true if sent.
  bool sendMessage(SyncMessage message) {
    final socket = _socket;
    if (socket == null || _state != NexclipConnectionState.connected) {
      return false;
    }
    try {
      socket.add(message.toJsonString());
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    }
  }

  /// Manually disconnects and cancels any pending auto-reconnect timers.
  Future<void> disconnect() async {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    await _closeSocketOnly();
    _connectedServerId = null;
    _connectedServerName = null;
    _setState(NexclipConnectionState.disconnected);
  }

  Future<void> _openConnection() async {
    final host = _host;
    final port = _port;
    final token = _token;
    if (host == null || host.isEmpty || port == null || token == null) {
      return;
    }

    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    await _closeSocketOnly();

    _setState(NexclipConnectionState.connecting);

    final scheme = _useTls ? 'wss' : 'ws';
    final uri = '$scheme://$host:$port/ws';

    try {
      HttpClient? customHttpClient;
      if (_useTls) {
        customHttpClient = HttpClient()
          ..badCertificateCallback =
              (X509Certificate cert, String certHost, int certPort) {
            if (_expectedTlsFingerprint != null &&
                _expectedTlsFingerprint!.isNotEmpty) {
              final actual = TlsConfig.certificateFingerprint(cert);
              return SecurityService.constantTimeEquals(
                actual.toLowerCase(),
                _expectedTlsFingerprint!.toLowerCase(),
              );
            }
            return false;
          };
      }

      final socket = await WebSocket.connect(
        uri,
        customClient: customHttpClient,
      ).timeout(const Duration(seconds: 6));

      if (_manualDisconnect || _disposed) {
        await socket.close();
        return;
      }

      _socket = socket;
      _setState(NexclipConnectionState.authenticating);

      _socketSubscription = socket.listen(
        (dynamic raw) {
          if (raw is! String) return;
          SyncMessage msg;
          try {
            msg = SyncMessage.fromJsonString(raw);
          } catch (_) {
            return;
          }

          if (msg.type == SyncMessageType.authOk) {
            _connectedServerId = msg.deviceId;
            _connectedServerName = msg.deviceName ?? host;
            _lastError = null;
            _setState(NexclipConnectionState.connected);
            _startHeartbeat();
            return;
          }

          if (msg.type == SyncMessageType.authError ||
              msg.type == SyncMessageType.revoke) {
            _lastError = msg.content.isNotEmpty
                ? msg.content
                : 'Authentication rejected by host';
            _manualDisconnect = true;
            _heartbeatTimer?.cancel();
            unawaited(_closeSocketOnly());
            _setState(NexclipConnectionState.error);
            return;
          }

          if (msg.type == SyncMessageType.pong) {
            return;
          }

          if (!_messageController.isClosed) {
            _messageController.add(msg);
          }
        },
        onDone: _handleSocketClosed,
        onError: (Object error) {
          _lastError = error.toString();
          _handleSocketClosed();
        },
        cancelOnError: true,
      );

      // Send authentication frame immediately upon upgrade.
      socket.add(
        SyncMessage.create(
          type: SyncMessageType.auth,
          deviceId: deviceId,
          deviceName: deviceName,
          platform: platform,
          token: token,
          content: 'pair_auth',
        ).toJsonString(),
      );
    } catch (e) {
      _lastError = e.toString();
      await _closeSocketOnly();
      if (_manualDisconnect || _disposed) {
        _setState(NexclipConnectionState.disconnected);
      } else if (_autoReconnect) {
        _scheduleReconnect();
      } else {
        _setState(NexclipConnectionState.error);
      }
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_state == NexclipConnectionState.connected) {
        sendMessage(
          SyncMessage.create(
            type: SyncMessageType.ping,
            deviceId: deviceId,
            deviceName: deviceName,
          ),
        );
      }
    });
  }

  void _handleSocketClosed() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    unawaited(_closeSocketOnly());

    if (_manualDisconnect || _disposed) {
      if (_state != NexclipConnectionState.error) {
        _setState(NexclipConnectionState.disconnected);
      }
      return;
    }

    if (_autoReconnect) {
      _scheduleReconnect();
    } else {
      _setState(NexclipConnectionState.disconnected);
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _setState(NexclipConnectionState.reconnecting);
    _reconnectTimer = Timer(_reconnectDelay, () {
      if (!_manualDisconnect && !_disposed) {
        unawaited(_openConnection());
      }
    });
  }

  Future<void> _closeSocketOnly() async {
    final sub = _socketSubscription;
    _socketSubscription = null;
    await sub?.cancel();

    final sock = _socket;
    _socket = null;
    if (sock != null) {
      try {
        await sock.close();
      } catch (_) {}
    }
  }

  void _setState(NexclipConnectionState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _stateController.close();
    await _messageController.close();
  }
}
