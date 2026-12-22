import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybank/calendar/calendar-page.dart';
import 'package:piggybank/categories/category-editor-page.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/records/add-record-page.dart';
import 'package:piggybank/records/components/period-panel.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:piggybank/statistics/insights-page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = SqliteDatabase.instance;
  final food = Category('Food', categoryType: CategoryType.expense);
  final fun = Category('Fun', categoryType: CategoryType.expense);
  final pay = Category('Pay', categoryType: CategoryType.income);

  setUpAll(() async {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Asia/Taipei';
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      PreferencesKeys.defaultCurrency: 'TWD',
      PreferencesKeys.walletsEnabled: false,
    });
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
    ServiceConfig.currencyLocale = const Locale('en', 'US');
    ServiceConfig.perCurrencyNumberFormatCache.clear();
    setNumberFormatCache();
    await TestDatabaseHelper.setupTestDatabase();
  });

  /// Lets the real database finish, then draws the result.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => page),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
  }

  testWidgets('an expense is saved once with the right sign', (tester) async {
    await tester.runAsync(() => db.addCategory(food));
    await open(tester, const AddRecordPage());

    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Enter an amount'), findsOneWidget);

    for (final key in ['1', '2', '0']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
    // A double tap must not store two records.
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await settle(tester);

    final records = (await tester.runAsync(db.getAllRecords))!;
    expect(records.single!.value, -120);
    expect(records.single!.category!.name, 'Food');
    await settle(tester);
    expect(find.byType(AddRecordPage), findsNothing);
  });

  testWidgets('a new category made while recording is selected', (
    tester,
  ) async {
    await open(tester, const AddRecordPage());
    // Nothing is added on its own; suggestions are one tap away.
    expect(find.text('Tap the ones you use to add them'), findsOneWidget);

    await tester.tap(find.text('New category'));
    await tester.pump();
    await settle(tester);
    expect(find.byType(CategoryEditorPage), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '衣服');
    await tester.pump();
    await tester.tap(find.text('Add and use'));
    await settle(tester);

    expect(find.byType(CategoryEditorPage), findsNothing);
    final saved = (await tester.runAsync(db.getAllCategories))!.single!;
    expect(saved.name, '衣服');
    expect(saved.iconEmoji, 'sticker:tshirt');
    expect(find.text('衣服'), findsWidgets);
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('large text', const Size(360, 740), 2.0),
    ('landscape', const Size(780, 360), 1.0),
  ]) {
    testWidgets('pages fit on $name', (tester) async {
      await tester.runAsync(() async {
        await db.addCategory(food);
        await db.addCategory(pay);
      });
      for (final page in [
        const AddRecordPage(),
        const CategoryEditorPage(type: CategoryType.expense),
        InsightsPage(loadLedger: _ledger([food, fun, pay]), now: _now),
        CalendarPage(loadLedger: _ledger([food, fun, pay])),
      ]) {
        await open(
          tester,
          page,
          size: size,
          textScale: scale,
          brightness: Brightness.dark,
        );
        expect(tester.takeException(), isNull, reason: '$page');
      }
    });
  }

  testWidgets('insights compare the running month with the same days', (
    tester,
  ) async {
    await open(
      tester,
      InsightsPage(loadLedger: _ledger([food, fun, pay]), now: _now),
    );
    // March 1-10: 300 + 100. February 1-10: 200; the 25th does not count.
    expect(
      find.textContaining('Compared with last month: spent'),
      findsOneWidget,
    );
    expect(find.textContaining('200 more'), findsWidgets);
    expect(find.text('Food'), findsOneWidget);

    await tester.tap(find.text('Income'));
    await tester.pump();
    expect(find.text('Pay'), findsOneWidget);
    expect(find.text('Food'), findsNothing);
  });

  testWidgets('the period panel picks a month and pages through years', (
    tester,
  ) async {
    PeriodChoice? choice;
    await open(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => choice = await showPeriodPanel(
              context,
              selected: DateTime(2026, 3),
            ),
            child: const Text('period'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('period'));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await settle(tester);
    expect(find.text('2025'), findsWidgets);
    await tester.tap(find.textContaining('Feb').first);
    await settle(tester);
    expect(choice, isA<MonthChoice>());
  });
}

final _now = DateTime(2026, 3, 10, 20);

Future<Ledger> Function(DateTime, DateTime) _ledger(List<Category> c) {
  final records = [
    Record(-300, 'a', c[0], DateTime.utc(2026, 3, 2, 4)),
    Record(-100, 'b', c[1], DateTime.utc(2026, 3, 9, 4)),
    Record(1000, 'c', c[2], DateTime.utc(2026, 3, 5, 4)),
    Record(-200, 'd', c[0], DateTime.utc(2026, 2, 5, 4)),
    Record(-900, 'e', c[0], DateTime.utc(2026, 2, 25, 4)),
  ];
  return (from, to) async => Ledger(records, const {}).between(from, to);
}
