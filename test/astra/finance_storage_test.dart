import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/models/backup.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/profile.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/database/sqlite-migration-service.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database raw;
  final db = SqliteDatabase.instance;
  final food = Category('Food', categoryType: CategoryType.expense);
  final trip = Category('Trip', categoryType: CategoryType.expense);
  final today = dayOf(DateTime.now());
  final yesterday = DateTime(today.year, today.month, today.day - 1);

  setUpAll(() {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Asia/Taipei';
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      PreferencesKeys.budgetsEnabled: true,
    });
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
    raw = await TestDatabaseHelper.setupTestDatabase();
    await ProfileService.instance.initialize();
    await db.addCategory(food);
    await db.addCategory(trip);
  });

  Future<Record> spend(double value, Category category, [String? from]) async {
    final record = Record(
      -value,
      null,
      category,
      DateTime.now().toUtc(),
      allocation: from,
    );
    await db.addRecord(record);
    return record;
  }

  Future<Fund> addFund({DateTime? from}) async {
    final fund = Fund('trip', name: 'Trip', startedOn: from ?? today);
    await FinanceService.saveFund(
      await FinanceService.load(),
      fund,
      categories: {'Trip'},
    );
    return fund;
  }

  Future<List<String?>> sources() async => [
    for (final record in await db.getAllRecords()) record.paidFrom,
  ];

  test('an older database gains sources and finance without changes', () async {
    final old = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(old.close);
    await SqliteMigrationService.onCreate(old, 39);
    // Exactly what a version 39 file looks like.
    await old.execute('DROP TRIGGER delete_profile_finance_items');
    await old.execute('DROP TABLE finance_items');
    await old.execute('ALTER TABLE records DROP COLUMN allocation');
    await old.execute(
      'ALTER TABLE recurrent_record_patterns DROP COLUMN allocation',
    );
    await old.insert('records', {
      'id': 'a',
      'datetime': 1,
      'timezone': 'Asia/Taipei',
      'value': -5.5,
      'category_name': 'Food',
      'category_type': 0,
      'profile_id': 1,
    });

    for (var i = 0; i < 2; i++) {
      await SqliteMigrationService.onUpgrade(old, 39, 40);
    }

    final row = (await old.query('records')).single;
    expect((row['value'], row['allocation']), (-5.5, null));
    expect(await old.query('finance_items'), isEmpty);
  });

  test('a linked category pays from the fund from that day on', () async {
    await db.addRecord(
      Record(-900, null, trip, yesterday.subtract(const Duration(days: 9)).toUtc()),
    );
    await addFund();
    await spend(300, trip);
    await spend(40, trip, Allocation.budget);
    await spend(50, food);
    expect(
      await sources(),
      unorderedEquals([null, 'fund:trip', 'budget', null]),
    );
  });

  test('money from funds and savings does not use the budget', () async {
    await addFund();
    await (await MonthlyBudget.load()).save(1000);
    await spend(300, trip);
    await spend(70, food, Allocation.savings);
    await spend(50, food);
    expect((await MonthlyBudget.load()).spent, 50);
  });

  test('unlinking a category does not change what was paid', () async {
    final fund = await addFund();
    await spend(300, trip);
    await FinanceService.saveFund(
      await FinanceService.load(),
      fund,
      categories: {},
    );
    await spend(20, trip);
    expect(await sources(), unorderedEquals(['fund:trip', null]));
  });

  test('deleting a fund returns its money and keeps the budget', () async {
    final fund = await addFund();
    await FinanceService.setCash(await FinanceService.load(), 10000);
    await FinanceService.move(await FinanceService.load(), fund, 4000);
    await spend(300, trip);
    await FinanceService.save([
      Wish('w', name: 'Okinawa', price: 1, fundId: 'trip'),
    ]);
    var summary = await FinanceService.load();
    expect((summary.inFunds, summary.savings), (3700, 6000));

    await FinanceService.deleteFund(summary, summary.funds.single.fund);

    summary = await FinanceService.load();
    expect((summary.cash, summary.savings), (9700, 9700));
    expect(summary.items.whereType<FundMove>(), isEmpty);
    expect(summary.wishes.single.payer, isNull);
    expect(await sources(), [Allocation.savings]);
  });

  test('a failed change leaves everything as it was', () async {
    final fund = await addFund();
    await spend(300, trip);
    await raw.execute(
      "CREATE TRIGGER refuse BEFORE DELETE ON finance_items "
      "BEGIN SELECT RAISE(ABORT, 'refused'); END",
    );
    await expectLater(
      FinanceService.deleteFund(await FinanceService.load(), fund),
      throwsA(anything),
    );
    expect(await sources(), ['fund:trip']);
    expect(await FinanceService.items(), hasLength(1));
  });

  test('renaming or deleting a category updates its fund', () async {
    await addFund();
    await spend(300, trip);
    await db.updateCategory(
      'Trip',
      CategoryType.expense,
      Category('Travel', categoryType: CategoryType.expense),
    );
    expect(await sources(), ['fund:trip']);
    await db.deleteCategory('Travel', CategoryType.expense);
    expect((await FinanceService.load()).funds.single.fund.categories, isEmpty);
  });

  test('the plan starts with the next salary and is booked once', () async {
    final pay = Category('Pay', categoryType: CategoryType.income);
    await db.addCategory(pay);
    Future<void> salary(DateTime day) => db.addRecord(
      Record(50000, null, pay, day.add(const Duration(hours: 12)).toUtc()),
    );
    final fund = await addFund(from: DateTime(today.year - 1));
    await salary(DateTime(today.year, today.month - 1, 5));
    await FinanceService.savePlan(
      await FinanceService.load(),
      income: 50000,
      budget: 20000,
      monthly: {fund: 4000},
    );
    expect((await FinanceService.load()).inFunds, 0);
    await salary(today);
    // Opening pages at the same time must not book it twice.
    await Future.wait([FinanceService.load(), FinanceService.load()]);
    final summary = await FinanceService.load();
    expect(summary.inFunds, 4000);
    expect(summary.budgetTarget, 20000);
    expect(summary.intoSavings, 26000);
  });

  test('loading without anything due does not write', () async {
    await addFund();
    await FinanceService.load();
    final before = SqliteDatabase.dataChangeNotifier.value;
    await FinanceService.load();
    expect(SqliteDatabase.dataChangeNotifier.value, before);
  });

  test('profiles do not see each other, and leave nothing behind', () async {
    await addFund();
    final other = await db.addProfile(Profile('Other'));
    await db.changeFinance(
      FinanceChange(save: [Fund('trip', name: 'Theirs', startedOn: today)]),
      profileId: other,
    );
    expect((await FinanceService.load()).funds.single.fund.name, 'Trip');
    await db.deleteProfileAndRecords(other);
    expect(await db.getFinanceItems(), hasLength(1));
  });

  test('a backup carries funds, sources and holdings', () async {
    await addFund();
    await spend(300, trip);
    await spend(70, food, Allocation.savings);
    expect(
      await FinanceService.addTrade(
        await FinanceService.load(),
        Trade(
          't',
          symbol: '0050',
          side: TradeSide.owned,
          shares: 10,
          price: 90,
          day: today,
        ),
      ),
      isTrue,
    );
    final backup = await db.readLocalBackup(
      packageName: 'test',
      appVersion: '1',
      userCurrencies: null,
      preferences: const {},
    );
    final copy = Backup.fromMap(
      jsonDecode(jsonEncode(backup.toMap())) as Map<String, dynamic>,
    );
    expect(
      copy.financeItems.map((item) => item.toMap()),
      backup.financeItems.map((item) => item.toMap()),
    );
    expect(copy.financeItems, hasLength(3));
    expect(
      copy.records.map((r) => r!.allocation),
      unorderedEquals([null, 'savings']),
    );
    // Files from before this version have neither.
    final old = backup.toMap()..remove('finance_items');
    expect(
      Backup.fromMap(jsonDecode(jsonEncode(old))).financeItems,
      isEmpty,
    );
  });

  test('what the device already has wins over a restored item', () async {
    await addFund();
    final profile = ProfileService.instance.activeProfileId!;
    await db.changeFinance(
      FinanceChange(
        keepExisting: true,
        save: [
          Fund('trip', name: 'Old', startedOn: today),
          Fund('new', name: 'New', startedOn: today),
        ],
      ),
      profileId: profile,
    );
    expect(
      (await FinanceService.load()).funds.map((f) => f.fund.name),
      unorderedEquals(['Trip', 'New']),
    );
  });

  test('a sale without shares is refused, also after a deletion', () async {
    Trade trade(String id, TradeSide side) => Trade(
      id,
      symbol: '0050',
      side: side,
      shares: 10,
      price: 90,
      day: today,
    );
    final buy = trade('buy', TradeSide.buy);
    Future<bool> add(Trade trade) async =>
        FinanceService.addTrade(await FinanceService.load(), trade);
    expect(await add(trade('early', TradeSide.sell)), isFalse);
    expect(await add(buy), isTrue);
    expect(await add(trade('sell', TradeSide.sell)), isTrue);
    expect(
      await FinanceService.deleteTrade(await FinanceService.load(), buy),
      isFalse,
    );
    expect((await FinanceService.load()).portfolio.trades, hasLength(2));
  });
}
