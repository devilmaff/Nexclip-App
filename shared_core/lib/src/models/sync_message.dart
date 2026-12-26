import 'dart:convert';
import 'package:uuid/uuid.dart';

/// Protocol message types exchanged between NEXCLIP nodes over WebSocket.
enum SyncMessageType {
  auth,
  authOk,
  authError,
  clipboard,
  ack,
  ping,
  pong,
  deviceList,
  revoke,
  futureTransfer;

  String toWire() {
    switch (this) {
      case SyncMessageType.auth:
        return 'auth';
      case SyncMessageType.authOk:
        return 'auth_ok';
      case SyncMessageType.authError:
        return 'auth_error';
      case SyncMessageType.clipboard:
        return 'clipboard';
      case SyncMessageType.ack:
        return 'ack';
      case SyncMessageType.ping:
        return 'ping';
      case SyncMessageType.pong:
        return 'pong';
      case SyncMessageType.deviceList:
        return 'device_list';
      case SyncMessageType.revoke:
        return 'revoke';
      case SyncMessageType.futureTransfer:
        return 'future_transfer';
    }
  }

  static SyncMessageType fromWire(String? value) {
    switch (value) {
      case 'auth':
        return SyncMessageType.auth;
      case 'auth_ok':
        return SyncMessageType.authOk;
      case 'auth_error':
        return SyncMessageType.authError;
      case 'clipboard':
        return SyncMessageType.clipboard;
      case 'ack':
        return SyncMessageType.ack;
      case 'ping':
        return SyncMessageType.ping;
      case 'pong':
        return SyncMessageType.pong;
      case 'device_list':
        return SyncMessageType.deviceList;
      case 'revoke':
        return SyncMessageType.revoke;
      case 'future_transfer':
        return SyncMessageType.futureTransfer;
      default:
        throw FormatException('Unknown NEXCLIP message type: $value');
    }
  }
}

/// Canonical JSON wire message for NEXCLIP clipboard and control frames.
class SyncMessage {
  static const Uuid _uuid = Uuid();
  static const int currentProtocolVersion = 1;

  final String id;
  final SyncMessageType type;
  final String deviceId;
  final String content;
  final String timestamp;
  final String? deviceName;
  final String? platform;
  final String? token;
  final String? contentHash;
  final String? ackForId;
  final int protocolVersion;
  final Map<String, dynamic>? metadata;

  const SyncMessage({
    required this.id,
    required this.type,
    required this.deviceId,
    required this.content,
    required this.timestamp,
    this.deviceName,
    this.platform,
    this.token,
    this.contentHash,
    this.ackForId,
    this.protocolVersion = currentProtocolVersion,
    this.metadata,
  });

  /// Creates a new [SyncMessage] with a generated UUID v4 and UTC ISO-8601 timestamp.
  factory SyncMessage.create({
    required SyncMessageType type,
    required String deviceId,
    String content = '',
    String? deviceName,
    String? platform,
    String? token,
    String? contentHash,
    String? ackForId,
    Map<String, dynamic>? metadata,
  }) {
    return SyncMessage(
      id: _uuid.v4(),
      type: type,
      deviceId: deviceId,
      content: content,
      timestamp: DateTime.now().toUtc().toIso8601String(),
      deviceName: deviceName,
      platform: platform,
      token: token,
      contentHash: contentHash,
      ackForId: ackForId,
      metadata: metadata,
    );
  }

  /// Parses a [SyncMessage] from a decoded JSON map.
  factory SyncMessage.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final deviceId = json['deviceId']?.toString();
    final timestamp = json['timestamp']?.toString();
    if (id == null || id.isEmpty || deviceId == null || deviceId.isEmpty) {
      throw const FormatException('SyncMessage missing required id or deviceId');
    }
    return SyncMessage(
      id: id,
      type: SyncMessageType.fromWire(json['type']?.toString()),
      deviceId: deviceId,
      content: json['content']?.toString() ?? '',
      timestamp: (timestamp != null && timestamp.isNotEmpty)
          ? timestamp
          : DateTime.now().toUtc().toIso8601String(),
      deviceName: json['deviceName']?.toString(),
      platform: json['platform']?.toString(),
      token: json['token']?.toString(),
      contentHash: json['contentHash']?.toString(),
      ackForId: json['ackForId']?.toString(),
      protocolVersion: (json['protocolVersion'] is int)
          ? json['protocolVersion'] as int
          : currentProtocolVersion,
      metadata: json['metadata'] is Map<String, dynamic>
          ? json['metadata'] as Map<String, dynamic>
          : null,
    );
  }

  /// Decodes a raw JSON string into a [SyncMessage].
  factory SyncMessage.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('SyncMessage JSON must be an object');
    }
    return SyncMessage.fromJson(decoded);
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'type': type.toWire(),
      'deviceId': deviceId,
      'content': content,
      'timestamp': timestamp,
      'protocolVersion': protocolVersion,
      if (deviceName != null) 'deviceName': deviceName,
      if (platform != null) 'platform': platform,
      if (token != null) 'token': token,
      if (contentHash != null) 'contentHash': contentHash,
      if (ackForId != null) 'ackForId': ackForId,
      if (metadata != null) 'metadata': metadata,
    };
  }

  String toJsonString() => jsonEncode(toJson());
}
