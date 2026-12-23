import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/records-per-day.dart';
import 'package:piggybank/models/recurrent-period.dart';
import 'package:piggybank/models/recurrent-record-pattern.dart';
import 'package:piggybank/records/components/records-per-day-card.dart';
import 'package:piggybank/records/edit-record-page.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/database/sqlite-migration-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = SqliteDatabase.instance;
  final food = Category(
    'Food',
    categoryType: CategoryType.expense,
    color: Colors.green,
  );

  setUpAll(() async {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'UTC';
    ServiceConfig.currencyLocale = const Locale('en', 'US');
    await initializeDateFormatting('en_US');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<Database> fresh([Map<String, Object> preferences = const {}]) async {
    SharedPreferences.setMockInitialValues(preferences);
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
    final raw = await TestDatabaseHelper.setupTestDatabase();
    await db.addCategory(food);
    return raw;
  }

  Record lunch({bool hidden = false}) => Record(
    -120,
    'Lunch',
    food,
    DateTime.utc(2026, 3, 1, 4),
    description: 'With the team',
    noteHidden: hidden,
    timeZoneName: 'UTC',
  );

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(home: page));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Widget list(Record record) => Scaffold(
    body: RecordsPerDayCard(
      RecordsPerDay(DateTime(2026, 3, 1), records: [record]),
    ),
  );

  testWidgets('the list shows notes unless a record turns its own off', (
    tester,
  ) async {
    await tester.runAsync(fresh);

    await pump(tester, list(lunch()));
    expect(find.text('With the team'), findsOneWidget);

    await pump(tester, const SizedBox());
    await pump(tester, list(lunch(hidden: true)));
    expect(find.text('With the team'), findsNothing);
    expect(find.text('Lunch'), findsOneWidget);
  });

  testWidgets('hiding the amounts hides the notes too', (tester) async {
    await tester.runAsync(fresh);
    addTearDown(() => ServiceConfig.privacyModeHiddenNotifier.value = false);
    await pump(tester, list(lunch()));

    ServiceConfig.privacyModeHiddenNotifier.value = true;
    await tester.pump();
    expect(find.text('With the team'), findsNothing);
    expect(find.text('Lunch'), findsOneWidget);

    ServiceConfig.privacyModeHiddenNotifier.value = false;
    await tester.pump();
    expect(find.text('With the team'), findsOneWidget);
  });

  testWidgets('the edit page switches the note of one record off', (
    tester,
  ) async {
    await tester.runAsync(fresh);
    final record = lunch();

    await pump(tester, EditRecordPage(passedRecord: record));
    final toggle = find.byType(SwitchListTile);
    await tester.ensureVisible(toggle);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pump();

    expect(record.noteHidden, isTrue);
  });

  testWidgets('no switch when the list shows no notes at all', (tester) async {
    await tester.runAsync(
      () => fresh({PreferencesKeys.homepageRecordNotesVisible: 0}),
    );

    await pump(tester, EditRecordPage(passedRecord: lunch()));

    expect(find.byType(SwitchListTile), findsNothing);
  });

  test('the choice is stored with the record', () async {
    await fresh();
    final id = await db.addRecord(lunch(hidden: true));
    expect((await db.getRecordById(id))!.noteHidden, isTrue);

    await db.updateRecordById(id, lunch());
    expect((await db.getRecordById(id))!.noteHidden, isFalse);
  });

  test('a recurring record passes the choice on', () {
    final pattern = RecurrentRecordPattern.fromRecord(
      lunch(hidden: true),
      RecurrentPeriod.EveryMonth,
    );
    expect(RecurrentRecordPattern.fromMap(pattern.toMap()).noteHidden, isTrue);
  });

  test('a version 40 database gains the column and keeps its records', () async {
    final raw = await fresh();
    await db.addRecord(lunch());
    for (final table in ['records', 'recurrent_record_patterns']) {
      await raw.execute('ALTER TABLE $table DROP COLUMN note_hidden');
    }

    await SqliteMigrationService.onUpgrade(raw, 40, SqliteDatabase.version);

    final record = (await db.getAllRecords()).single;
    expect(record.description, 'With the team');
    expect(record.noteHidden, isFalse);
    await db.addRecurrentRecordPattern(
      RecurrentRecordPattern.fromRecord(
        lunch(hidden: true),
        RecurrentPeriod.EveryMonth,
      ),
    );
    expect((await db.getRecurrentRecordPatterns()).single.noteHidden, isTrue);
  });
}
