import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybank/models/backup.dart';
import 'package:piggybank/models/budget-type.dart';
import 'package:piggybank/models/budget.dart';
import 'package:piggybank/models/profile.dart';
import 'package:piggybank/models/record-tag-association.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/recurrent-period.dart';
import 'package:piggybank/models/recurrent-record-pattern.dart';
import 'package:piggybank/models/wallet.dart';
import 'package:piggybank/services/backup-service.dart';
import 'package:piggybank/services/csv_import_service.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/local-backup-format.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

PreparedLocalBackup syntheticBackup({
  int destinationWallet = 22,
  int? recurringDestinationWallet,
}) {
  final date = DateTime.utc(2025, 1, 15);
  final transfer = Record(
    -320,
    'Synthetic transfer',
    null,
    date,
    id: 'backup-record',
    profileId: 20,
    walletId: 21,
    transferWalletId: destinationWallet,
    transferValue: 10,
    timeZoneName: 'Etc/UTC',
  );
  return LocalBackupFormat.decode(
    LocalBackupFormat.encode(
      Backup(
        'test.ledger',
        '1.0',
        SqliteDatabase.version.toString(),
        [],
        [transfer],
        [
          RecurrentRecordPattern.fromRecord(
            transfer,
            RecurrentPeriod.EveryMonth,
            id: 'backup-pattern',
          )..transferWalletId = recurringDestinationWallet ?? destinationWallet,
        ],
        [RecordTagAssociation(recordId: 'backup-record', tagName: 'synthetic')],
        profiles: [Profile('Imported ledger', id: 20)],
        wallets: [
          Wallet('Source', id: 21, currency: 'TWD', profileId: 20),
          Wallet('Destination', id: 22, currency: 'USD', profileId: 20),
        ],
        budgets: [
          Budget(
            name: 'Synthetic budget',
            targetAmount: 90,
            startDate: date,
            budgetType: BudgetType.expense,
            profileId: 20,
            walletIds: [22],
          ),
        ],
        preferences: {PreferencesKeys.showFutureRecords: true},
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database sql;
  late SharedPreferences preferences;
  late int notifications;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Etc/UTC';
    PackageInfo.setMockInitialValues(
      appName: 'Synthetic ledger',
      packageName: 'test.ledger',
      version: '1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  setUp(() async {
    sql = await TestDatabaseHelper.setupTestDatabase();
    SharedPreferences.setMockInitialValues({
      PreferencesKeys.showFutureRecords: false,
    });
    preferences = await SharedPreferences.getInstance();
    ServiceConfig.sharedPreferences = preferences;
    BackupService.database = SqliteDatabase.instance;
    notifications = 0;
    SqliteDatabase.onDatabaseChanged = () => notifications++;
  });

  tearDown(() async {
    SqliteDatabase.onDatabaseChanged = null;
    SqliteDatabase.setDatabaseForTesting(null);
    ServiceConfig.sharedPreferences = null;
    await sql.close();
  });

  Future<Map<String, List<Map<String, Object?>>>> databaseContents() async => {
    for (final table in [
      'profiles',
      'wallets',
      'categories',
      'records',
      'records_tags',
      'recurrent_record_patterns',
      'budgets',
      'csv_import_batches',
    ])
      table: await sql.query(table, orderBy: 'rowid'),
  };

  test(
    'late write failure rolls back every table and permits a safe retry',
    () async {
      await sql.insert('records', {
        'id': 'local-record',
        'profile_id': (await sql.query('profiles')).single['id'],
        'wallet_id': (await sql.query('wallets')).single['id'],
        'value': 15.5,
        'datetime': DateTime.utc(2025).millisecondsSinceEpoch,
        'timezone': 'Etc/UTC',
      });
      await sql.insert('records_tags', {
        'record_id': 'local-record',
        'tag_name': 'local-tag',
      });
      await sql.execute('''
      CREATE TRIGGER reject_backup_budget BEFORE INSERT ON budgets
      BEGIN SELECT RAISE(ABORT, 'synthetic test failure'); END
    ''');
      final before = await databaseContents();
      final prepared = syntheticBackup();

      expect(
        await BackupService.restorePreparedBackupWithResult(prepared),
        BackupRestoreResult.failed,
      );
      expect(await databaseContents(), before);
      expect(preferences.getBool(PreferencesKeys.showFutureRecords), isFalse);
      expect(notifications, 0);

      await sql.execute('DROP TRIGGER reject_backup_budget');
      expect(await BackupService.restorePreparedBackup(prepared), isTrue);
      expect(preferences.getBool(PreferencesKeys.showFutureRecords), isTrue);
      expect(notifications, 1);

      final record = (await sql.query(
        'records',
        where: 'id = ?',
        whereArgs: ['backup-record'],
      )).single;
      final pattern = (await sql.query('recurrent_record_patterns')).single;
      expect(record['value'], -320.0);
      expect(record['transfer_value'], 10.0);
      expect(pattern['wallet_id'], record['wallet_id']);
      expect(pattern['transfer_wallet_id'], record['transfer_wallet_id']);
      expect(pattern['transfer_wallet_id'], isNot(22));
      expect(
        await sql.query(
          'records_tags',
          where: 'record_id = ?',
          whereArgs: ['backup-record'],
        ),
        [
          {'record_id': 'backup-record', 'tag_name': 'synthetic'},
        ],
      );
      expect(await sql.query('budgets'), hasLength(1));
    },
  );

  test(
    'unmapped transfers leave the original database and preferences intact',
    () async {
      final before = await databaseContents();
      for (final prepared in [
        syntheticBackup(destinationWallet: 999),
        syntheticBackup(destinationWallet: 21),
        syntheticBackup(recurringDestinationWallet: 999),
      ]) {
        expect(
          await BackupService.restorePreparedBackupWithResult(prepared),
          BackupRestoreResult.unresolvedTransfer,
        );
        expect(await databaseContents(), before);
        expect(preferences.getBool(PreferencesKeys.showFutureRecords), isFalse);
        expect(notifications, 0);
      }
    },
  );

  test(
    'an ID added after review must be reviewed before any restore writes',
    () async {
      final prepared = syntheticBackup();
      final review = await BackupService.reviewPreparedBackup(prepared);
      expect(review.newRecords, 1);
      await sql.insert('records', {
        'id': 'backup-record',
        'title': 'Created after review',
        'value': 88.5,
        'datetime': DateTime.utc(2025).millisecondsSinceEpoch,
        'timezone': 'Etc/UTC',
      });
      final before = await databaseContents();
      var pointRequested = false;

      expect(
        await BackupService.restorePreparedBackupWithResult(
          prepared,
          confirmedReview: review,
          restorePointDirectory: () async {
            pointRequested = true;
            throw StateError('Outdated reviews must stop before backup');
          },
        ),
        BackupRestoreResult.reviewChanged,
      );
      expect(await databaseContents(), before);
      expect(pointRequested, isFalse);
      expect(notifications, 0);

      final refreshed = await BackupService.reviewPreparedBackup(prepared);
      expect(refreshed.conflicts.single.local.value, 88.5);
      expect(
        await BackupService.restorePreparedBackupWithResult(
          prepared,
          confirmedReview: refreshed,
        ),
        BackupRestoreResult.restored,
      );
      final record = (await sql.query('records')).single;
      expect(record['value'], 88.5);
      expect(record['title'], 'Created after review');
    },
  );

  test(
    'vivo acceptance fixture imports, backs up, and merges with local edits',
    () async {
      final previousTimezone = ServiceConfig.localTimezone;
      ServiceConfig.localTimezone = 'Asia/Taipei';
      addTearDown(() => ServiceConfig.localTimezone = previousTimezone);
      final directory = await Directory.systemTemp.createTemp('astra_vivo_');
      addTearDown(() => directory.delete(recursive: true));
      final pointDirectory = Directory('${directory.path}/points');
      final source = File('test/fixtures/vivo-acceptance.csv');
      final parsed = CsvImportService.parseCsv(await source.readAsString());
      final mapping = CsvImportService.autoMap(parsed.headers);
      final preview = CsvImportService.buildPreview(parsed.rows, mapping);
      expect(preview.totalParsableRows, 5);
      expect(preview.invalidRows, [
        (row: 6, invalidAmount: false, invalidDate: true),
      ]);
      expect(preview.income, '1000');
      expect(preview.expenses, '300');
      expect(preview.net, '700');
      expect(preview.zeroAmountRows, 1);

      final profile = (await sql.query('profiles')).single['id'] as int;
      final database = SqliteDatabase.instance;
      Future<double?> balance() async => (await database.getWalletsBalanceAsOf(
        DateTime.utc(2025, 1, 31),
        profileId: profile,
      )).single.balance;
      Future<CsvImportResult> importFixture() => CsvImportService.importRecords(
        parsed.rows,
        mapping,
        database: database,
        targetProfileId: profile,
      );
      final imported = await importFixture();
      expect(imported.imported, 5);
      expect(imported.skippedErrors, 1);
      expect((await importFixture()).wasAlreadyImported, isTrue);
      expect(await balance(), 700);

      final initial = (await database.getAllRecords()).whereType<Record>();
      final meals = initial.where((record) => record.title == '測試餐費');
      expect(meals.map((record) => record.id).toSet(), hasLength(2));
      expect(
        initial
            .singleWhere((record) => record.title == '測試零元')
            .category
            ?.categoryType
            ?.name,
        'expense',
      );
      final fare = initial.singleWhere((record) => record.title == '測試車資');
      expect(fare.utcDateTime, DateTime.utc(2025, 1, 12, 16));
      final file = await BackupService.createJsonBackupFile(
        directoryPath: directory.path,
      );
      final backup = await BackupService.prepareLocalBackup(file);
      expect(backup.hasChecksum, isTrue);
      expect(backup.data.records, hasLength(5));

      await database.updateRecordById(fare.id, fare..value = -80);
      await database.deleteRecordById(meals.first.id);
      final review = await BackupService.reviewPreparedBackup(backup);
      expect(review.newRecords, 1);
      expect(review.identicalRecords, 3);
      expect(review.conflicts.single.local.value, -80);
      expect(review.conflicts.single.incoming.value, -50);
      expect(
        await BackupService.restorePreparedBackupWithResult(
          backup,
          confirmedReview: review,
          restorePointDirectory: () async => pointDirectory,
        ),
        BackupRestoreResult.restored,
      );
      final restored = (await database.getAllRecords()).whereType<Record>();
      expect(restored, hasLength(5));
      expect(restored.fold<num>(0, (sum, record) => sum + record.value!), 670);
      expect(await balance(), 670);
      expect((await database.getRecordById(fare.id!))?.value, -80);

      final points = await BackupService.listRestorePoints(
        directory: pointDirectory,
      );
      final recovery = await BackupService.prepareLocalBackup(
        points.single.file,
      );
      expect(recovery.hasChecksum, isTrue);
      expect(recovery.data.records, hasLength(4));
      expect(
        recovery.data.records.whereType<Record>().fold<num>(
          0,
          (sum, record) => sum + record.value!,
        ),
        795,
      );
    },
  );

  test(
    'a rejected optional setting reports a committed financial restore',
    () async {
      final previous = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _RejectingSettingsStore();
      addTearDown(() => SharedPreferencesStorePlatform.instance = previous);

      final result = await BackupService.restorePreparedBackupWithResult(
        syntheticBackup(),
      );

      expect(result, BackupRestoreResult.restoredWithPreferenceErrors);
      expect(await sql.query('records'), hasLength(1));
      expect(preferences.getBool(PreferencesKeys.showFutureRecords), isFalse);
      expect(notifications, 1);
    },
  );

  test(
    'a successful restore retains and exports the verified original ledger',
    () async {
      final directory = await Directory.systemTemp.createTemp('astra_points_');
      addTearDown(() => directory.delete(recursive: true));
      final exportDirectory = Directory('${directory.path}/export');
      await sql.insert('records', {
        'id': 'before-restore',
        'profile_id': (await sql.query('profiles')).single['id'],
        'wallet_id': (await sql.query('wallets')).single['id'],
        'value': 77.25,
        'datetime': DateTime.utc(2025).millisecondsSinceEpoch,
        'timezone': 'Etc/UTC',
      });
      expect(
        await BackupService.restorePreparedBackupWithResult(
          syntheticBackup(),
          restorePointDirectory: () async => directory,
        ),
        BackupRestoreResult.restored,
      );

      final points = await BackupService.listRestorePoints(
        directory: directory,
      );
      final recovery = await BackupService.prepareLocalBackup(
        points.single.file,
      );
      expect(recovery.hasChecksum, isTrue);
      expect(recovery.data.records.single?.id, 'before-restore');
      expect(recovery.data.records.single?.value, 77.25);
      expect(
        recovery.data.preferences[PreferencesKeys.showFutureRecords],
        isFalse,
      );
      expect(await sql.query('records'), hasLength(2));

      final exported = await BackupService.exportRestorePoint(
        points.single.file,
        encryptionPassword: 'synthetic-test-only',
        exportDirectory: exportDirectory,
      );
      expect(await BackupService.isEncrypted(exported), isTrue);
      final decoded = await BackupService.prepareLocalBackup(
        exported,
        encryptionPassword: 'synthetic-test-only',
      );
      expect(decoded.data.records.single?.id, 'before-restore');
      expect(decoded.createdAt, recovery.createdAt);

      expect(
        await BackupService.restorePreparedBackupWithResult(
          syntheticBackup(destinationWallet: 999),
          restorePointDirectory: () async => directory,
        ),
        BackupRestoreResult.unresolvedTransfer,
      );
      expect(
        (await BackupService.listRestorePoints(directory: directory))
            .single
            .file
            .path,
        points.single.file.path,
      );
    },
  );

  test(
    'an unavailable restore point directory stops before any changes',
    () async {
      final directory = await Directory.systemTemp.createTemp('astra_points_');
      addTearDown(() => directory.delete(recursive: true));
      final nonDirectory = await File('${directory.path}/file').create();
      final before = await databaseContents();

      expect(
        await BackupService.restorePreparedBackupWithResult(
          syntheticBackup(),
          restorePointDirectory: () async => Directory(nonDirectory.path),
        ),
        BackupRestoreResult.restorePointFailed,
      );
      expect(await databaseContents(), before);
      expect(preferences.getBool(PreferencesKeys.showFutureRecords), isFalse);
      expect(notifications, 0);
    },
  );

  test(
    'clearing local restore artifacts leaves separately saved copies',
    () async {
      final root = await Directory.systemTemp.createTemp('astra_clear_points_');
      addTearDown(() => root.delete(recursive: true));
      final points = await Directory('${root.path}/points').create();
      final exports = await Directory('${root.path}/exports').create();
      final separate = await File('${root.path}/saved_backup.json').create();
      await File('${points.path}/restore_point_example_obackup.json').create();
      await File('${exports.path}/shared_obackup.json').create();

      await BackupService.clearRestorePoints(
        pointDirectory: points,
        exportDirectory: exports,
      );

      expect(await points.exists(), isFalse);
      expect(await exports.exists(), isFalse);
      expect(await separate.exists(), isTrue);
    },
  );
}

class _RejectingSettingsStore extends InMemorySharedPreferencesStore {
  _RejectingSettingsStore()
    : super.withData({'flutter.${PreferencesKeys.showFutureRecords}': false});

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}
