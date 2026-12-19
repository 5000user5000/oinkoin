import 'package:flutter_test/flutter_test.dart';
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
}

class _RejectingSettingsStore extends InMemorySharedPreferencesStore {
  _RejectingSettingsStore()
    : super.withData({'flutter.${PreferencesKeys.showFutureRecords}': false});

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}
