import '../models/clipboard_item.dart';
import '../models/file_transfer_record.dart';
import '../models/paired_device.dart';

/// Shared SQLite schema definitions for both Android (`sqflite`) and Windows (`sqflite_common_ffi`).
class NexclipSqlSchema {
  static const int databaseVersion = 2;
  static const String databaseFileName = 'nexclip.db';

  static const String createClipboardTable = '''
CREATE TABLE IF NOT EXISTS clipboard_history (
  id TEXT PRIMARY KEY,
  content TEXT NOT NULL,
  content_hash TEXT NOT NULL,
  source_device_id TEXT NOT NULL,
  source_device_name TEXT NOT NULL,
  direction TEXT NOT NULL,
  timestamp TEXT NOT NULL,
  is_sensitive INTEGER NOT NULL DEFAULT 0,
  pinned INTEGER NOT NULL DEFAULT 0
);
''';

  static const String createClipboardTimestampIndex = '''
CREATE INDEX IF NOT EXISTS idx_clipboard_timestamp
ON clipboard_history (timestamp DESC);
''';

  static const String createPairedDevicesTable = '''
CREATE TABLE IF NOT EXISTS paired_devices (
  device_id TEXT PRIMARY KEY,
  device_name TEXT NOT NULL,
  platform TEXT NOT NULL,
  auth_token TEXT NOT NULL,
  host TEXT,
  port INTEGER,
  paired_at TEXT NOT NULL,
  last_seen_at TEXT,
  is_revoked INTEGER NOT NULL DEFAULT 0,
  use_tls INTEGER NOT NULL DEFAULT 0,
  tls_fingerprint TEXT
);
''';

  static const String createFileTransfersTable = '''
CREATE TABLE IF NOT EXISTS file_transfers (
  transfer_id TEXT PRIMARY KEY,
  file_name TEXT NOT NULL,
  byte_length INTEGER NOT NULL,
  bytes_transferred INTEGER NOT NULL DEFAULT 0,
  direction TEXT NOT NULL,
  status TEXT NOT NULL,
  peer_device_id TEXT NOT NULL,
  peer_device_name TEXT NOT NULL,
  local_path TEXT,
  exported_path TEXT,
  error_message TEXT,
  created_at TEXT NOT NULL
);
''';

  static const String createFileTransfersTimestampIndex = '''
CREATE INDEX IF NOT EXISTS idx_file_transfers_created
ON file_transfers (created_at DESC);
''';
}

/// Abstract repository for persisted clipboard history.
abstract class ClipboardRepository {
  Future<void> insertItem(ClipboardItem item, {int maxItems = 200});
  Future<List<ClipboardItem>> getHistory({String? query, int limit = 200});
  Future<void> deleteItem(String id);
  Future<void> togglePin(String id, bool pinned);
  Future<void> clearAll();
}

/// Abstract repository for paired devices and tokens.
abstract class PairedDeviceRepository {
  Future<void> upsertDevice(PairedDevice device);
  Future<List<PairedDevice>> getAllDevices({bool includeRevoked = false});
  Future<PairedDevice?> getDeviceById(String deviceId);
  Future<void> revokeDevice(String deviceId);
  Future<void> removeDevice(String deviceId);
}

/// Abstract repository for persisted sent and received file transfer history.
abstract class FileTransferRepository {
  Future<void> upsertTransfer(FileTransferRecord record, {int maxItems = 200});
  Future<List<FileTransferRecord>> getTransfers({String? query, int limit = 200});
  Future<void> deleteTransfer(String transferId);
  Future<void> clearTransfers();
}

/// Fast in-memory implementation used in unit tests and Phase 1 bootstrapping.
class InMemoryClipboardRepository implements ClipboardRepository {
  final List<ClipboardItem> _items = <ClipboardItem>[];

  @override
  Future<void> insertItem(ClipboardItem item, {int maxItems = 200}) async {
    _items.removeWhere((existing) => existing.id == item.id);
    _items.insert(0, item);
    if (maxItems > 0 && _items.length > maxItems) {
      // Preserve pinned items when trimming oldest unpinned items.
      while (_items.length > maxItems) {
        final idx = _items.lastIndexWhere((e) => !e.pinned);
        if (idx == -1) {
          _items.removeLast();
        } else {
          _items.removeAt(idx);
        }
      }
    }
  }

  @override
  Future<List<ClipboardItem>> getHistory({String? query, int limit = 200}) async {
    Iterable<ClipboardItem> result = _items;
    if (query != null && query.trim().isNotEmpty) {
      final needle = query.trim().toLowerCase();
      result = result.where(
        (item) =>
            item.content.toLowerCase().contains(needle) ||
            item.sourceDeviceName.toLowerCase().contains(needle),
      );
    }
    return result.take(limit).toList(growable: false);
  }

  @override
  Future<void> deleteItem(String id) async {
    _items.removeWhere((e) => e.id == id);
  }

  @override
  Future<void> togglePin(String id, bool pinned) async {
    final index = _items.indexWhere((e) => e.id == id);
    if (index != -1) {
      _items[index] = _items[index].copyWith(pinned: pinned);
    }
  }

  @override
  Future<void> clearAll() async {
    _items.clear();
  }
}

/// In-memory repository for paired devices used in unit tests and bootstrapping.
class InMemoryPairedDeviceRepository implements PairedDeviceRepository {
  final Map<String, PairedDevice> _devices = <String, PairedDevice>{};

  @override
  Future<void> upsertDevice(PairedDevice device) async {
    _devices[device.deviceId] = device;
  }

  @override
  Future<List<PairedDevice>> getAllDevices({bool includeRevoked = false}) async {
    return _devices.values
        .where((d) => includeRevoked || !d.isRevoked)
        .toList(growable: false);
  }

  @override
  Future<PairedDevice?> getDeviceById(String deviceId) async => _devices[deviceId];

  @override
  Future<void> revokeDevice(String deviceId) async {
    final existing = _devices[deviceId];
    if (existing != null) {
      _devices[deviceId] = existing.copyWith(isRevoked: true, isConnected: false);
    }
  }

  @override
  Future<void> removeDevice(String deviceId) async {
    _devices.remove(deviceId);
  }
}

/// In-memory repository for file transfer history used in unit/widget tests.
class InMemoryFileTransferRepository implements FileTransferRepository {
  final List<FileTransferRecord> _transfers = <FileTransferRecord>[];

  @override
  Future<void> upsertTransfer(
    FileTransferRecord record, {
    int maxItems = 200,
  }) async {
    _transfers.removeWhere((e) => e.transferId == record.transferId);
    _transfers.insert(0, record);
    if (maxItems > 0 && _transfers.length > maxItems) {
      _transfers.removeRange(maxItems, _transfers.length);
    }
  }

  @override
  Future<List<FileTransferRecord>> getTransfers({
    String? query,
    int limit = 200,
  }) async {
    Iterable<FileTransferRecord> result = _transfers;
    if (query != null && query.trim().isNotEmpty) {
      final needle = query.trim().toLowerCase();
      result = result.where(
        (t) =>
            t.fileName.toLowerCase().contains(needle) ||
            t.peerDeviceName.toLowerCase().contains(needle),
      );
    }
    return result.take(limit).toList(growable: false);
  }

  @override
  Future<void> deleteTransfer(String transferId) async {
    _transfers.removeWhere((e) => e.transferId == transferId);
  }

  @override
  Future<void> clearTransfers() async {
    _transfers.clear();
  }
}
