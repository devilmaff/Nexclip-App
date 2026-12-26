import 'connection_status.dart';

/// Persisted clipboard entry stored in local history.
class ClipboardItem {
  final String id;
  final String content;
  final String contentHash;
  final String sourceDeviceId;
  final String sourceDeviceName;
  final ClipboardDirection direction;
  final DateTime timestamp;
  final bool isSensitive;
  final bool pinned;

  const ClipboardItem({
    required this.id,
    required this.content,
    required this.contentHash,
    required this.sourceDeviceId,
    required this.sourceDeviceName,
    required this.direction,
    required this.timestamp,
    this.isSensitive = false,
    this.pinned = false,
  });

  ClipboardItem copyWith({
    String? id,
    String? content,
    String? contentHash,
    String? sourceDeviceId,
    String? sourceDeviceName,
    ClipboardDirection? direction,
    DateTime? timestamp,
    bool? isSensitive,
    bool? pinned,
  }) {
    return ClipboardItem(
      id: id ?? this.id,
      content: content ?? this.content,
      contentHash: contentHash ?? this.contentHash,
      sourceDeviceId: sourceDeviceId ?? this.sourceDeviceId,
      sourceDeviceName: sourceDeviceName ?? this.sourceDeviceName,
      direction: direction ?? this.direction,
      timestamp: timestamp ?? this.timestamp,
      isSensitive: isSensitive ?? this.isSensitive,
      pinned: pinned ?? this.pinned,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'content': content,
      'content_hash': contentHash,
      'source_device_id': sourceDeviceId,
      'source_device_name': sourceDeviceName,
      'direction': direction.name,
      'timestamp': timestamp.toUtc().toIso8601String(),
      'is_sensitive': isSensitive ? 1 : 0,
      'pinned': pinned ? 1 : 0,
    };
  }

  factory ClipboardItem.fromMap(Map<String, dynamic> map) {
    return ClipboardItem(
      id: map['id'].toString(),
      content: map['content'].toString(),
      contentHash: map['content_hash'].toString(),
      sourceDeviceId: map['source_device_id'].toString(),
      sourceDeviceName: map['source_device_name']?.toString() ?? 'Unknown Device',
      direction: ClipboardDirection.values.firstWhere(
        (d) => d.name == map['direction']?.toString(),
        orElse: () => ClipboardDirection.local,
      ),
      timestamp: DateTime.tryParse(map['timestamp']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      isSensitive: (map['is_sensitive'] == 1 || map['is_sensitive'] == true),
      pinned: (map['pinned'] == 1 || map['pinned'] == true),
    );
  }
}
