import '../models/connection_status.dart';

/// Maximum supported file transfer size: 2 GiB (2,147,483,648 bytes).
const int nexclipMaxFileSizeBytes = 2 * 1024 * 1024 * 1024;

/// Lifecycle state of a streamed LAN file transfer.
enum FileTransferStatus {
  pending,
  transferring,
  completed,
  failed,
  cancelled,
}

/// Tracks metadata and live progress for a file shared over NEXCLIP.
class FileTransferRecord {
  final String transferId;
  final String fileName;
  final int byteLength;
  final int bytesTransferred;
  final ClipboardDirection direction;
  final FileTransferStatus status;
  final String peerDeviceId;
  final String peerDeviceName;
  final String? localPath;
  final String? exportedPath;
  final String? transferToken;
  final String? errorMessage;
  final DateTime createdAt;

  const FileTransferRecord({
    required this.transferId,
    required this.fileName,
    required this.byteLength,
    this.bytesTransferred = 0,
    required this.direction,
    required this.status,
    required this.peerDeviceId,
    required this.peerDeviceName,
    this.localPath,
    this.exportedPath,
    this.transferToken,
    this.errorMessage,
    required this.createdAt,
  });

  double get progress {
    if (byteLength <= 0) {
      return status == FileTransferStatus.completed ? 1.0 : 0.0;
    }
    return (bytesTransferred / byteLength).clamp(0.0, 1.0);
  }

  FileTransferRecord copyWith({
    int? bytesTransferred,
    FileTransferStatus? status,
    String? localPath,
    String? exportedPath,
    String? errorMessage,
  }) {
    return FileTransferRecord(
      transferId: transferId,
      fileName: fileName,
      byteLength: byteLength,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      direction: direction,
      status: status ?? this.status,
      peerDeviceId: peerDeviceId,
      peerDeviceName: peerDeviceName,
      localPath: localPath ?? this.localPath,
      exportedPath: exportedPath ?? this.exportedPath,
      transferToken: transferToken,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'transfer_id': transferId,
      'file_name': fileName,
      'byte_length': byteLength,
      'bytes_transferred': bytesTransferred,
      'direction': direction.name,
      'status': status.name,
      'peer_device_id': peerDeviceId,
      'peer_device_name': peerDeviceName,
      'local_path': localPath,
      'exported_path': exportedPath,
      'error_message': errorMessage,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory FileTransferRecord.fromMap(Map<String, dynamic> map) {
    return FileTransferRecord(
      transferId: map['transfer_id'].toString(),
      fileName: map['file_name'].toString(),
      byteLength: map['byte_length'] is int
          ? map['byte_length'] as int
          : int.tryParse(map['byte_length']?.toString() ?? '') ?? 0,
      bytesTransferred: map['bytes_transferred'] is int
          ? map['bytes_transferred'] as int
          : int.tryParse(map['bytes_transferred']?.toString() ?? '') ?? 0,
      direction: ClipboardDirection.values.firstWhere(
        (d) => d.name == map['direction']?.toString(),
        orElse: () => ClipboardDirection.incoming,
      ),
      status: FileTransferStatus.values.firstWhere(
        (s) => s.name == map['status']?.toString(),
        orElse: () => FileTransferStatus.completed,
      ),
      peerDeviceId: map['peer_device_id']?.toString() ?? 'unknown',
      peerDeviceName: map['peer_device_name']?.toString() ?? 'Device',
      localPath: map['local_path']?.toString(),
      exportedPath: map['exported_path']?.toString(),
      errorMessage: map['error_message']?.toString(),
      createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
    );
  }

  /// Human-readable byte size (B, KB, MB, GB).
  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

typedef TransferDirection = ClipboardDirection;
typedef TransferPlatform = DevicePlatform;
