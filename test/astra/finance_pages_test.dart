import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-page.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/finance/plan-page.dart';
import 'package:piggybank/finance/stock-prices.dart';
import 'package:piggybank/finance/stocks-page.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/records/add-record-page.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = SqliteDatabase.instance;
  final food = Category('Food', categoryType: CategoryType.expense);
  final trip = Category('Trip', categoryType: CategoryType.expense);
  final today = dayOf(DateTime.now());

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
      PreferencesKeys.budgetsEnabled: true,
    });
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
    ServiceConfig.currencyLocale = const Locale('en', 'US');
    ServiceConfig.perCurrencyNumberFormatCache.clear();
    setNumberFormatCache();
    await TestDatabaseHelper.setupTestDatabase();
    await ProfileService.instance.initialize();
    await db.addCategory(food);
    await db.addCategory(trip);
  });

  Future<void> settle(WidgetTester tester, [int rounds = 6]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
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
        home: page,
      ),
    );
    await settle(tester);
  }

  /// A ledger with everything in use.
  Future<void> seed({bool milestoneDue = false}) async {
    await FinanceService.setCash(await FinanceService.load(), 500000);
    final fund = Fund(
      'trip',
      name: 'Trip fund',
      sticker: 'travel',
      startedOn: today,
      target: 60000,
    );
    await FinanceService.saveFund(
      await FinanceService.load(),
      fund,
      categories: {'Trip'},
    );
    final reserve = Fund.reserve(today);
    await FinanceService.savePlan(
      await FinanceService.load(),
      income: 60000,
      budget: 20000,
      monthly: {fund: 4000, reserve: 5000},
    );
    await FinanceService.move(await FinanceService.load(), fund, 20000);
    await FinanceService.move(await FinanceService.load(), reserve, 90000);
    await FinanceService.addTrade(
      await FinanceService.load(),
      Trade(
        'buy',
        symbol: '0050',
        side: TradeSide.owned,
        shares: 1000,
        price: 80,
        day: today,
      ),
    );
    await FinanceService.save([
      Wish('w1', name: 'Headphones', price: 9000),
      Wish('w2', name: 'Okinawa', price: 30000, fundId: 'trip', position: 1),
      Milestone(
        'm1',
        goal: MilestoneGoal.assets,
        target: milestoneDue ? 100000 : 9000000,
      ),
      Milestone('m2', goal: MilestoneGoal.custom, name: 'Loan', position: 1),
      OtherAsset('o1', name: 'Policy', value: 70000, updatedOn: today),
    ]);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.last);
    await tester.pump();
    await tester.tap(finder.last);
    await settle(tester);
  }

  testWidgets('starts by asking for the deposits, then follows them', (
    tester,
  ) async {
    await open(tester, const FinancePage());
    await tap(tester, find.text('Enter my savings'));
    await tester.enterText(find.byType(TextField), '120000');
    await tester.pump();
    await tap(tester, find.text('Save'));
    expect(find.textContaining('120,000'), findsWidgets);
    expect(find.text('General savings'), findsOneWidget);
  });

  testWidgets('every section fits small, large and dark screens', (
    tester,
  ) async {
    await tester.runAsync(seed);
    for (final (size, brightness, scale) in [
      (const Size(320, 568), Brightness.light, 1.0),
      (const Size(360, 780), Brightness.dark, 1.8),
      (const Size(844, 390), Brightness.dark, 1.0),
    ]) {
      await open(
        tester,
        const FinancePage(),
        size: size,
        brightness: brightness,
        textScale: scale,
      );
      for (final tab in ['Deposits', 'Goals', 'Assets']) {
        await tester.tap(find.text(tab).first);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.drag(find.byType(ListView).first, const Offset(0, -900));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: '$tab $size');
        await tester.drag(find.byType(ListView).first, const Offset(0, 1800));
        await tester.pump(const Duration(milliseconds: 400));
      }
      for (final page in [const PlanPage(), const StocksPage()]) {
        await open(
          tester,
          page,
          size: size,
          brightness: brightness,
          textScale: scale,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, -700));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: '$page $size');
      }
    }
  });

  testWidgets('money moves between savings and a fund within its limits', (
    tester,
  ) async {
    await tester.runAsync(seed);
    await open(tester, const FinancePage());
    await tap(tester, find.text('Trip fund'));
    await tap(tester, find.text('Take out'));
    await tester.enterText(find.byType(TextField), '20001');
    await tester.pump();
    FilledButton button() => tester.widget(find.byType(FilledButton).last);
    expect(button().onPressed, isNull);
    await tester.enterText(find.byType(TextField), '5000');
    await tester.pump();
    await tester.tap(find.byType(FilledButton).last);
    await settle(tester);
    final summary = await tester.runAsync(FinanceService.load);
    expect(summary!.inFunds, 15000);
    expect(summary.cash, 500000);
  });

  testWidgets('a new fund guesses its category from the name', (tester) async {
    await tester.runAsync(
      () async =>
          FinanceService.setCash(await FinanceService.load(), 100000),
    );
    await open(tester, const FinancePage());
    await tap(tester, find.text('New fund'));
    await tester.enterText(find.byType(TextField).at(0), 'Trip fund');
    await tester.enterText(find.byType(TextField).at(1), '3000');
    await tester.pump();
    await tap(tester, find.text('Save'));
    final summary = await tester.runAsync(FinanceService.load);
    final fund = summary!.funds.single.fund;
    expect(fund.categories.keys, ['Trip']);
    expect(fund.monthly, 3000);
  });

  testWidgets('the entry page shows and changes who pays', (tester) async {
    await tester.runAsync(seed);
    await open(tester, const AddRecordPage());
    await tester.tap(find.text('Food').last);
    await tester.pump();
    for (final key in ['5', '0', '0']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
    expect(find.textContaining('From the budget'), findsOneWidget);
    expect(find.textContaining('19,500'), findsOneWidget);

    await tester.tap(find.text('Trip').last);
    await tester.pump();
    expect(find.textContaining('Trip fund pays'), findsOneWidget);

    await tap(tester, find.textContaining('Trip fund pays'));
    await tap(tester, find.text('General savings'));
    expect(find.textContaining('General savings pays'), findsOneWidget);
    await tester.tap(find.text('Save and add another'));
    await settle(tester);
    // The next entry decides by itself again.
    for (final key in ['1', '0']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
    await tester.tap(find.text('Save and add another'));
    await settle(tester);

    // Let the message close.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);

    final records = await tester.runAsync(() => db.getAllRecords());
    expect(
      records!.map((r) => r.paidFrom),
      unorderedEquals(['savings', 'fund:trip']),
    );
  });

  testWidgets('the plan is saved with the budget', (tester) async {
    await tester.runAsync(seed);
    await open(tester, const PlanPage());
    await tester.enterText(find.byType(TextField), '70000');
    await tester.pump();
    expect(find.textContaining('41,000'), findsWidgets);
    await tester.tap(find.text('Save'));
    await settle(tester);
    final summary = await tester.runAsync(FinanceService.load);
    expect(
      (summary!.monthlyIncome, summary.intoSavings, summary.budgetTarget),
      (70000, 41000, 20000),
    );
  });

  testWidgets('a reached milestone is celebrated once', (tester) async {
    await tester.runAsync(() => seed(milestoneDue: true));
    await open(tester, const FinancePage());
    expect(find.textContaining('Congratulations'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.textContaining('Congratulations'), findsNothing);
    await open(tester, const FinancePage());
    expect(find.textContaining('Congratulations'), findsNothing);
  });

  testWidgets('prices load only on request, and an error keeps them', (
    tester,
  ) async {
    await tester.runAsync(seed);
    var requests = 0;
    await open(
      tester,
      StocksPage(
        prices: StockPrices(
          download: (_) async {
            requests++;
            throw const FormatException('offline');
          },
        ),
      ),
    );
    expect(requests, 0);
    await tap(tester, find.text('Update prices'));
    expect(requests, 1);
    expect(find.textContaining('Could not get prices'), findsOneWidget);
    expect(find.textContaining('80,000'), findsWidgets);
  });

  testWidgets('hidden amounts are hidden everywhere', (tester) async {
    await tester.runAsync(seed);
    ServiceConfig.privacyModeEnabledNotifier.value = true;
    ServiceConfig.privacyModeHiddenNotifier.value = true;
    addTearDown(() {
      ServiceConfig.privacyModeEnabledNotifier.value = false;
      ServiceConfig.privacyModeHiddenNotifier.value = false;
    });
    await open(tester, const FinancePage());
    for (final tab in ['Deposits', 'Goals', 'Assets']) {
      await tester.tap(find.text(tab).first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining(RegExp(r'\d,\d{3}')), findsNothing);
    }
  });
}
