import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('SQLite FFI schema persists clipboard history and paired devices', () async {
    sqfliteFfiInit();
    final tempDir = await Directory.systemTemp.createTemp('nexclip_db_test_');
    final dbPath = p.join(tempDir.path, NexclipSqlSchema.databaseFileName);

    final db = await databaseFactoryFfi.openDatabase(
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
      ),
    );

    final item = ClipboardItem(
      id: 'item-1',
      content: 'SQLite persistence check',
      contentHash: SecurityService.hashContent('SQLite persistence check'),
      sourceDeviceId: 'android-1',
      sourceDeviceName: 'Pixel 9',
      direction: ClipboardDirection.incoming,
      timestamp: DateTime.utc(2026, 12, 24, 10, 0, 0),
    );

    await db.insert('clipboard_history', item.toMap());
    final rows = await db.query('clipboard_history');
    expect(rows.length, 1);
    expect(ClipboardItem.fromMap(rows.first).content, 'SQLite persistence check');

    final device = PairedDevice(
      deviceId: 'android-1',
      deviceName: 'Pixel 9',
      platform: DevicePlatform.android,
      authToken: 'secret-token',
      host: '192.168.1.50',
      port: 48755,
      pairedAt: DateTime.utc(2026, 12, 24, 10, 0, 0),
    );
    await db.insert('paired_devices', device.toMap());
    final devRows = await db.query('paired_devices');
    expect(devRows.length, 1);
    expect(PairedDevice.fromMap(devRows.first).deviceName, 'Pixel 9');

    final xfer = FileTransferRecord(
      transferId: 'xfer-sql-1',
      fileName: 'notes.txt',
      byteLength: 1024,
      bytesTransferred: 1024,
      direction: ClipboardDirection.outgoing,
      status: FileTransferStatus.completed,
      peerDeviceId: 'android-1',
      peerDeviceName: 'Pixel 9',
      localPath: r'C:\temp\notes.txt',
      createdAt: DateTime.utc(2026, 12, 24, 10, 5, 0),
    );
    await db.insert('file_transfers', xfer.toMap());
    final xferRows = await db.query('file_transfers');
    expect(xferRows.length, 1);
    expect(FileTransferRecord.fromMap(xferRows.first).fileName, 'notes.txt');

    await db.close();
    await tempDir.delete(recursive: true);
  });
}
