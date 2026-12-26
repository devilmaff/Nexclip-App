import 'connection_status.dart';

/// Represents a paired peer device authorized for NEXCLIP clipboard sync.
class PairedDevice {
  final String deviceId;
  final String deviceName;
  final DevicePlatform platform;
  final String authToken;
  final String? host;
  final int? port;
  final DateTime pairedAt;
  final DateTime? lastSeenAt;
  final bool isConnected;
  final bool isRevoked;
  final bool useTls;
  final String? tlsFingerprint;

  const PairedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.authToken,
    this.host,
    this.port,
    required this.pairedAt,
    this.lastSeenAt,
    this.isConnected = false,
    this.isRevoked = false,
    this.useTls = false,
    this.tlsFingerprint,
  });

  PairedDevice copyWith({
    String? deviceId,
    String? deviceName,
    DevicePlatform? platform,
    String? authToken,
    String? host,
    int? port,
    DateTime? pairedAt,
    DateTime? lastSeenAt,
    bool? isConnected,
    bool? isRevoked,
    bool? useTls,
    String? tlsFingerprint,
  }) {
    return PairedDevice(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      platform: platform ?? this.platform,
      authToken: authToken ?? this.authToken,
      host: host ?? this.host,
      port: port ?? this.port,
      pairedAt: pairedAt ?? this.pairedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      isConnected: isConnected ?? this.isConnected,
      isRevoked: isRevoked ?? this.isRevoked,
      useTls: useTls ?? this.useTls,
      tlsFingerprint: tlsFingerprint ?? this.tlsFingerprint,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'device_id': deviceId,
      'device_name': deviceName,
      'platform': platform.name,
      'auth_token': authToken,
      'host': host,
      'port': port,
      'paired_at': pairedAt.toUtc().toIso8601String(),
      'last_seen_at': lastSeenAt?.toUtc().toIso8601String(),
      'is_revoked': isRevoked ? 1 : 0,
      'use_tls': useTls ? 1 : 0,
      'tls_fingerprint': tlsFingerprint,
    };
  }

  factory PairedDevice.fromMap(Map<String, dynamic> map) {
    return PairedDevice(
      deviceId: map['device_id'].toString(),
      deviceName: map['device_name'].toString(),
      platform: DevicePlatform.fromString(map['platform']?.toString()),
      authToken: map['auth_token'].toString(),
      host: map['host']?.toString(),
      port: map['port'] is int
          ? map['port'] as int
          : int.tryParse(map['port']?.toString() ?? ''),
      pairedAt: DateTime.tryParse(map['paired_at']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      lastSeenAt: map['last_seen_at'] != null
          ? DateTime.tryParse(map['last_seen_at'].toString())?.toUtc()
          : null,
      isConnected: map['is_connected'] == true || map['is_connected'] == 1,
      isRevoked: map['is_revoked'] == true || map['is_revoked'] == 1,
      useTls: map['use_tls'] == true || map['use_tls'] == 1,
      tlsFingerprint: map['tls_fingerprint']?.toString(),
    );
  }
}
