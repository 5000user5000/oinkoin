import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:piggybank/models/backup.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/backup-service.dart';
import 'package:piggybank/services/local-backup-format.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'backup_service_test.mocks.dart';

void main() {
  setUpAll(tz.initializeTimeZones);

  Backup exampleBackup({String schema = '38'}) => Backup(
    'example.ledger',
    '1.0',
    schema,
    [],
    [
      Record(
        4.25,
        'Synthetic payment',
        null,
        DateTime.utc(2025),
        timeZoneName: 'Etc/UTC',
      ),
    ],
    [],
    [],
  );

  test('versioned data keeps compatibility with the Oinkoin JSON shape', () {
    final encoded = LocalBackupFormat.encode(exampleBackup());
    final raw = jsonDecode(encoded) as Map<String, dynamic>;
    expect(Backup.fromMap(raw).records.single?.value, 4.25);

    final verified = LocalBackupFormat.decode(encoded);
    expect(verified.hasChecksum, isTrue);
    expect(verified.createdAt, isNotNull);
    expect(verified.data.records.single?.value, 4.25);
  });

  test('checksum covers amounts and backup metadata', () {
    final encoded = LocalBackupFormat.encode(exampleBackup());
    final data = jsonDecode(encoded) as Map<String, dynamic>;
    data['records'][0]['value'] = 0;
    expect(
      () => LocalBackupFormat.decode(jsonEncode(data)),
      throwsFormatException,
    );
    final metadata = jsonDecode(encoded) as Map<String, dynamic>;
    metadata['astra_backup']['backup_id'] = 'another-id';
    expect(
      () => LocalBackupFormat.decode(jsonEncode(metadata)),
      throwsFormatException,
    );
    metadata['astra_backup']['format_version'] = 999;
    expect(
      () => LocalBackupFormat.decode(jsonEncode(metadata)),
      throwsFormatException,
    );
  });

  test('older valid JSON is readable and unrelated JSON is rejected', () {
    final verified = LocalBackupFormat.decode(
      jsonEncode(exampleBackup().toMap()),
    );
    expect(verified.hasChecksum, isFalse);
    expect(verified.data.records.single?.value, 4.25);
    expect(
      () => LocalBackupFormat.decode('{"unrelated": true}'),
      throwsFormatException,
    );
  });

  test(
    'invalid and newer files are rejected before any restore writes',
    () async {
      final original = BackupService.database;
      final database = MockDatabaseInterface();
      BackupService.database = database;
      addTearDown(() {
        BackupService.database = original;
      });
      final temporary = await Directory.systemTemp.createTemp(
        'astra_backup_test_',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final file = File('${temporary.path}/backup.json');
      await file.writeAsString(
        LocalBackupFormat.encode(exampleBackup(schema: '999')),
      );
      expect(await BackupService.importDataFromBackupFile(file), isFalse);
      await file.writeAsString('{"astra_backup":');
      expect(await BackupService.importDataFromBackupFile(file), isFalse);
      verifyZeroInteractions(database);
    },
  );

  test(
    'prepared content is independent of later changes to the source file',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'astra_backup_test_',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final file = File('${temporary.path}/backup.json');
      await file.writeAsString(LocalBackupFormat.encode(exampleBackup()));
      final prepared = await BackupService.prepareLocalBackup(file);
      await file.writeAsString('different source');
      expect(prepared.data.records.single?.value, 4.25);
    },
  );
}
