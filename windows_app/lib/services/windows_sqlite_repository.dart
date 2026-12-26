import 'package:nexclip_core/nexclip_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SQLite-backed persistence for Windows desktop using `sqflite_common_ffi`.
class WindowsSqliteRepository
    implements
        ClipboardRepository,
        PairedDeviceRepository,
        FileTransferRepository {
  Database? _db;
  static bool _ffiInitialized = false;

  Future<Database> _getDb() async {
    if (_db != null) return _db!;
    if (!_ffiInitialized) {
      sqfliteFfiInit();
      _ffiInitialized = true;
    }

    final supportDir = await getApplicationSupportDirectory();
    final dbPath = p.join(supportDir.path, NexclipSqlSchema.databaseFileName);
    _db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: NexclipSqlSchema.databaseVersion,
        onCreate: (db, version) async {
          await db.execute(NexclipSqlSchema.createClipboardTable);
          await db.execute(NexclipSqlSchema.createClipboardTimestampIndex);
          await db.execute(NexclipSqlSchema.createPairedDevicesTable);
          await db.execute(NexclipSqlSchema.createFileTransfersTable);
          await db.execute(NexclipSqlSchema.createFileTransfersTimestampIndex);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute(NexclipSqlSchema.createFileTransfersTable);
            await db.execute(
              NexclipSqlSchema.createFileTransfersTimestampIndex,
            );
          }
        },
      ),
    );
    return _db!;
  }

  @override
  Future<void> insertItem(ClipboardItem item, {int maxItems = 200}) async {
    final db = await _getDb();
    await db.insert(
      'clipboard_history',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    if (maxItems > 0) {
      await db.rawDelete(
        '''
        DELETE FROM clipboard_history
        WHERE pinned = 0 AND id NOT IN (
          SELECT id FROM clipboard_history
          ORDER BY timestamp DESC
          LIMIT ?
        )
        ''',
        [maxItems],
      );
    }
  }

  @override
  Future<List<ClipboardItem>> getHistory({String? query, int limit = 200}) async {
    final db = await _getDb();
    final List<Map<String, Object?>> rows;
    if (query != null && query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      rows = await db.query(
        'clipboard_history',
        where: 'content LIKE ? OR source_device_name LIKE ?',
        whereArgs: [like, like],
        orderBy: 'pinned DESC, timestamp DESC',
        limit: limit,
      );
    } else {
      rows = await db.query(
        'clipboard_history',
        orderBy: 'pinned DESC, timestamp DESC',
        limit: limit,
      );
    }
    return rows.map(ClipboardItem.fromMap).toList(growable: false);
  }

  @override
  Future<void> deleteItem(String id) async {
    final db = await _getDb();
    await db.delete('clipboard_history', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> togglePin(String id, bool pinned) async {
    final db = await _getDb();
    await db.update(
      'clipboard_history',
      <String, Object?>{'pinned': pinned ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> clearAll() async {
    final db = await _getDb();
    await db.delete('clipboard_history');
  }

  @override
  Future<void> upsertDevice(PairedDevice device) async {
    final db = await _getDb();
    await db.insert(
      'paired_devices',
      device.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<PairedDevice>> getAllDevices({bool includeRevoked = false}) async {
    final db = await _getDb();
    final rows = await db.query(
      'paired_devices',
      where: includeRevoked ? null : 'is_revoked = 0',
      orderBy: 'paired_at DESC',
    );
    return rows.map(PairedDevice.fromMap).toList(growable: false);
  }

  @override
  Future<PairedDevice?> getDeviceById(String deviceId) async {
    final db = await _getDb();
    final rows = await db.query(
      'paired_devices',
      where: 'device_id = ?',
      whereArgs: [deviceId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PairedDevice.fromMap(rows.first);
  }

  @override
  Future<void> revokeDevice(String deviceId) async {
    final db = await _getDb();
    await db.update(
      'paired_devices',
      <String, Object?>{'is_revoked': 1},
      where: 'device_id = ?',
      whereArgs: [deviceId],
    );
  }

  @override
  Future<void> removeDevice(String deviceId) async {
    final db = await _getDb();
    await db.delete(
      'paired_devices',
      where: 'device_id = ?',
      whereArgs: [deviceId],
    );
  }

  @override
  Future<void> upsertTransfer(
    FileTransferRecord record, {
    int maxItems = 200,
  }) async {
    final db = await _getDb();
    await db.insert(
      'file_transfers',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (maxItems > 0) {
      await db.rawDelete(
        '''
        DELETE FROM file_transfers
        WHERE transfer_id NOT IN (
          SELECT transfer_id FROM file_transfers
          ORDER BY created_at DESC
          LIMIT ?
        )
        ''',
        [maxItems],
      );
    }
  }

  @override
  Future<List<FileTransferRecord>> getTransfers({
    String? query,
    int limit = 200,
  }) async {
    final db = await _getDb();
    final List<Map<String, Object?>> rows;
    if (query != null && query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      rows = await db.query(
        'file_transfers',
        where: 'file_name LIKE ? OR peer_device_name LIKE ?',
        whereArgs: [like, like],
        orderBy: 'created_at DESC',
        limit: limit,
      );
    } else {
      rows = await db.query(
        'file_transfers',
        orderBy: 'created_at DESC',
        limit: limit,
      );
    }
    return rows.map(FileTransferRecord.fromMap).toList(growable: false);
  }

  @override
  Future<void> deleteTransfer(String transferId) async {
    final db = await _getDb();
    await db.delete(
      'file_transfers',
      where: 'transfer_id = ?',
      whereArgs: [transferId],
    );
  }

  @override
  Future<void> clearTransfers() async {
    final db = await _getDb();
    await db.delete('file_transfers');
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
