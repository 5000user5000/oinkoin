import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/services/database/sqlite-migration-service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'v37 upgrade adds receipt storage without changing existing records',
    () async {
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp(
        'astra_csv_schema_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/upgrade.db';
      final original = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 37,
          onCreate: (db, version) async {
            await db.execute('CREATE TABLE profiles (id INTEGER PRIMARY KEY)');
            await db.execute(
              'CREATE TABLE records (id TEXT PRIMARY KEY, value REAL)',
            );
            await db.insert('profiles', {'id': 1});
            await db.insert('records', {'id': 'synthetic', 'value': -4.25});
          },
        ),
      );
      await original.close();

      final upgraded = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
        version: 38,
          onUpgrade: SqliteMigrationService.onUpgrade,
        ),
      );
      addTearDown(upgraded.close);
      expect(await upgraded.getVersion(), 38);
      expect(await upgraded.query('records'), [
        {'id': 'synthetic', 'value': -4.25},
      ]);
      expect(await upgraded.query('csv_import_batches'), isEmpty);
      await upgraded.insert('csv_import_batches', {
        'id': 'test-batch',
        'profile_id': 1,
        'fingerprint': 'synthetic-fingerprint',
        'imported_at': 0,
        'source_records': '{}',
      });
      await upgraded.delete('profiles', where: 'id = ?', whereArgs: [1]);
      expect(await upgraded.query('csv_import_batches'), isEmpty);
    },
  );
}
