import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybank/calendar/calendar-page.dart';
import 'package:piggybank/categories/categories-tab-page-edit.dart';
import 'package:piggybank/categories/category-editor-page.dart';
import 'package:piggybank/components/astra-controls.dart';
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
    await settle(tester);

    expect(find.byType(CategoryEditorPage), findsNothing);
    final saved = (await tester.runAsync(db.getAllCategories))!.single!;
    expect(saved.name, '衣服');
    expect(saved.iconEmoji, 'sticker:tshirt');
    expect(find.text('衣服'), findsWidgets);
  });

  testWidgets('time and note stay in view with many categories', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        await db.addCategory(
          Category('C$i', categoryType: CategoryType.expense),
        );
      }
    });
    await open(tester, const AddRecordPage());
    final keypadTop = tester.getTopLeft(find.text('7')).dy;
    for (final label in ['Today', 'Record name', 'Note']) {
      final pill = find.ancestor(
        of: find.textContaining(label),
        matching: find.byType(PillButton),
      );
      // The test font is wide; only sideways scrolling may be needed.
      await tester.ensureVisible(pill);
      await tester.pump();
      expect(pill.hitTestable(), findsOneWidget, reason: label);
      expect(tester.getBottomLeft(pill).dy, lessThan(keypadTop));
    }

    await tester.tap(find.textContaining('Note'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'two\nlines');
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(find.text('two lines'), findsOneWidget);
    await tester.tap(find.text('5').last);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    final records = (await tester.runAsync(db.getAllRecords))!;
    expect(records.single.description, 'two\nlines');
  });

  testWidgets('holding a category moves it while recording', (tester) async {
    await tester.runAsync(() async {
      for (var i = 10; i < 50; i++) {
        await db.addCategory(
          Category('C$i', categoryType: CategoryType.expense),
        );
      }
    });
    Future<List<String>> saved() async {
      final all = (await tester.runAsync(db.getAllCategories))!
        ..sort((a, b) => a!.sortOrder!.compareTo(b!.sortOrder!));
      return [for (final category in all) category!.name!];
    }

    await open(tester, const AddRecordPage());
    final start = tester.getCenter(find.text('C13'));
    final target = tester.getCenter(find.text('C10').last);

    // A swipe right away scrolls and moves nothing.
    await tester.dragFrom(start, const Offset(0, -60));
    await settle(tester);
    expect(tester.getCenter(find.text('C13')).dy, lessThan(start.dy));
    await tester.dragFrom(start, const Offset(0, 200));
    await settle(tester);
    expect(tester.getCenter(find.text('C13')), start);

    var hold = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 10; i++) {
      await hold.moveBy((target - start) / 10);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await hold.up();
    await settle(tester);
    expect((await saved()).take(5), ['C13', 'C10', 'C11', 'C12', 'C14']);
    expect(tester.getCenter(find.text('C13')), target);

    // Held at the lower edge, the page scrolls on to the hidden categories.
    hold = await tester.startGesture(target);
    await tester.pump(const Duration(milliseconds: 600));
    final edge = tester.getBottomLeft(find.byType(CustomScrollView)).dy;
    await hold.moveTo(Offset(target.dx, edge));
    for (var i = 0; i < 150; i++) {
      await hold.moveBy(Offset(0, i.isEven ? 1 : -1));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await hold.up();
    await settle(tester);
    expect((await saved()).indexOf('C13'), greaterThan(16));
  });

  testWidgets('dragged categories keep their order while recording', (
    tester,
  ) async {
    final names = ['A', 'B', 'C'];
    await tester.runAsync(() async {
      for (final name in names) {
        await db.addCategory(
          Category(name, categoryType: CategoryType.expense),
        );
      }
      // The most used one comes first until the user decides otherwise.
      await db.addRecord(
        Record(
          -1,
          null,
          Category('C', categoryType: CategoryType.expense),
          DateTime.now().toUtc(),
        ),
      );
    });
    List<String> shown() => [...names]
      ..sort((a, b) {
        final x = tester.getCenter(find.text(a).last);
        final y = tester.getCenter(find.text(b).last);
        return x.dy == y.dy ? x.dx.compareTo(y.dx) : x.dy.compareTo(y.dy);
      });

    await open(tester, const AddRecordPage());
    expect(shown(), ['C', 'A', 'B']);

    await tester.tap(find.text('Edit'));
    await tester.pump();
    await settle(tester);
    expect(find.byType(TabCategories), findsOneWidget);
    final before = shown();
    final drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).first),
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    final after = [before[1], before[2], before[0]];
    expect(shown(), after);

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await settle(tester);
    expect(find.byType(TabCategories), findsNothing);
    expect(shown(), after);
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
