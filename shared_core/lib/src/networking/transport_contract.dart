import '../models/sync_message.dart';

/// Abstract transport contract allowing future Phase 4 transports (such as
/// Bluetooth Low Energy GATT backup) to plug into NEXCLIP alongside Wi-Fi WebSockets.
abstract class NexclipTransport {
  String get transportName;
  bool get isAvailable;
  bool get isConnected;

  Stream<SyncMessage> get incomingMessages;
  Future<bool> send(SyncMessage message);
  Future<void> disconnect();
}

/// Phase 4 capability descriptor for chunked file/image transfers over LAN.
///
/// Not active in Phase 1–3 text sync; reserved for Phase 4 binary/chunked payloads.
class FileTransferManifest {
  final String transferId;
  final String fileName;
  final String mimeType;
  final int byteLength;
  final String sha256Hex;

  const FileTransferManifest({
    required this.transferId,
    required this.fileName,
    required this.mimeType,
    required this.byteLength,
    required this.sha256Hex,
  });

  Map<String, dynamic> toMetadata() => <String, dynamic>{
        'transferId': transferId,
        'fileName': fileName,
        'mimeType': mimeType,
        'byteLength': byteLength,
        'sha256': sha256Hex,
      };
}
