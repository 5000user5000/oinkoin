import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/models/budget-type.dart';
import 'package:piggybank/models/budget.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/recurrent-period.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database raw;
  final db = SqliteDatabase.instance;
  final food = Category('Food', categoryType: CategoryType.expense);

  setUpAll(() {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Asia/Taipei';
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
    raw = await TestDatabaseHelper.setupTestDatabase();
    await db.addCategory(food);
  });

  Record lunch(double value) => Record(
    value,
    'Lunch',
    food,
    DateTime.utc(2026, 3, 1, 4),
    tags: {'work'},
  );

  Budget budget(List<String> categories, [BudgetType type = BudgetType.expense]) =>
      Budget(
        name: 'Plan',
        targetAmount: 1000,
        budgetType: type,
        startDate: DateTime(2026, 3, 1),
        recurrentPeriod: RecurrentPeriod.EveryMonth,
        categoryNames: categories,
      );

  test('renaming a category keeps its records and budgets together', () async {
    await db.addRecord(lunch(-120));
    await db.addBudget(budget(['Food', 'Rent']));

    await db.updateCategory(
      'Food',
      CategoryType.expense,
      Category('Meals', categoryType: CategoryType.expense),
    );

    expect((await db.getAllRecords()).single!.category!.name, 'Meals');
    expect(
      (await db.getBudgets()).single.categoryNames,
      unorderedEquals(['Meals', 'Rent']),
    );
  });

  test('a failed delete leaves the category and all its records', () async {
    await db.addRecord(lunch(-120));
    await raw.execute(
      "CREATE TRIGGER refuse BEFORE DELETE ON records "
      "BEGIN SELECT RAISE(ABORT, 'refused'); END",
    );

    try {
      await db.deleteCategory('Food', CategoryType.expense);
    } catch (_) {}

    expect(await db.getCategory('Food', CategoryType.expense), isNotNull);
    expect(await db.getAllRecords(), hasLength(1));
  });

  test('a record and its tags are stored together or not at all', () async {
    await raw.execute(
      "CREATE TRIGGER refuse BEFORE INSERT ON records_tags "
      "BEGIN SELECT RAISE(ABORT, 'refused'); END",
    );

    await expectLater(db.addRecord(lunch(-120)), throwsA(anything));

    expect(await db.getAllRecords(), isEmpty);
  });

  test('the home budget is the monthly one that covers everything', () {
    expect(monthlyBudgetOf([budget(['Food'])]), isNull);
    expect(monthlyBudgetOf([budget([], BudgetType.saving)]), isNull);
    final all = budget([]);
    expect(monthlyBudgetOf([budget(['Food']), all]), same(all));
  });

  test('the budget slider has round steps and room to move', () {
    for (final current in [0.0, 900.0, 18000.0, 25000.0, 1.0e9]) {
      final range = budgetSliderRange(current: current, usual: null);
      expect(range.max, greaterThan(current));
      expect(range.max / range.step, inInclusiveRange(1, 126));
    }
  });
}
