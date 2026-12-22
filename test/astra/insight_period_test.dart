import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/models/budget-type.dart';
import 'package:piggybank/models/budget.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/recurrent-period.dart';
import 'package:piggybank/records/frequent-records.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/statistics/insight-period.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;

void main() {
  final food = Category('Food', categoryType: CategoryType.expense);
  final bus = Category('Bus', categoryType: CategoryType.expense);
  final pay = Category('Pay', categoryType: CategoryType.income);

  setUpAll(() async {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'UTC';
    SharedPreferences.setMockInitialValues({});
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
  });

  Record record(double value, Category category, DateTime day, {String? title}) =>
      Record(
        value,
        title,
        category,
        DateTime.utc(day.year, day.month, day.day, 12),
        timeZoneName: 'UTC',
      );

  group('InsightPeriod', () {
    final now = DateTime(2026, 12, 22, 15);

    test('a running month is compared with the same days', () {
      final previous = InsightPeriod.month(now).previous(now);
      expect(previous.from, DateTime(2026, 11));
      expect(previous.to, DateTime(2026, 11, 22, 23, 59, 59));
    });

    test('a finished month is compared with the whole month before', () {
      final previous = InsightPeriod.month(DateTime(2026, 3, 5)).previous(now);
      expect(previous.from, DateTime(2026, 2));
      expect(previous.to, DateTime(2026, 2, 28, 23, 59, 59));
    });

    test('the 31st is compared with the last day of a shorter month', () {
      final today = DateTime(2026, 3, 31, 9);
      final previous = InsightPeriod.month(today).previous(today);
      expect(previous.to, DateTime(2026, 2, 28, 23, 59, 59));
    });

    test('six months and years cover whole months', () {
      final half = InsightPeriod.sixMonths(now);
      expect(half.from, DateTime(2026, 7));
      expect(half.buckets, hasLength(6));
      expect(half.previous(DateTime(2027, 2)).from, DateTime(2026));
      final year = InsightPeriod.year(2026);
      expect(year.buckets, hasLength(12));
      expect(year.previous(now).to, DateTime(2025, 12, 22, 23, 59, 59));
    });

    test('a custom month start keeps its day in every bar', () {
      final period = InsightPeriod.month(DateTime(2026, 2, 28), startDay: 31);
      expect(period.from, DateTime(2026, 2, 28));
      expect(period.buckets.first, DateTime(2025, 9, 30));
      expect(period.previous(now).from, DateTime(2026, 1, 31));
    });

    test('custom ranges compare equal lengths and pick readable bars', () {
      final week = InsightPeriod.custom(
        DateTime(2026, 5, 11),
        DateTime(2026, 5, 17),
      );
      expect(week.previous(now).from, DateTime(2026, 5, 4));
      expect(week.previous(now).to, DateTime(2026, 5, 10, 23, 59, 59));
      expect(week.buckets, hasLength(7));
      final quarter = InsightPeriod.custom(
        DateTime(2026, 1, 15),
        DateTime(2026, 4, 2),
      );
      expect(quarter.buckets, [
        DateTime(2026, 1, 15),
        DateTime(2026, 2),
        DateTime(2026, 3),
        DateTime(2026, 4),
      ]);
      expect(
        InsightPeriod.custom(DateTime(1996), DateTime(2026)).buckets,
        hasLength(31),
      );
    });

    test('planned records after today are not counted', () {
      final period = InsightPeriod.month(now);
      expect(period.elapsedEnd(now), DateTime(2026, 12, 22, 23, 59, 59));
      expect(
        InsightPeriod.month(DateTime(2026, 11)).elapsedEnd(now),
        DateTime(2026, 11, 30, 23, 59, 59),
      );
    });
  });

  group('Ledger', () {
    test('leaves transfers out and lets refunds lower the spending', () {
      final ledger = Ledger([
        record(-100, food, DateTime(2026, 5, 1)),
        record(20, food, DateTime(2026, 5, 2)),
        record(500, pay, DateTime(2026, 5, 3)),
        Record(
          -999,
          null,
          null,
          DateTime.utc(2026, 5, 4),
          walletId: 1,
          transferWalletId: 2,
        ),
      ], const {});
      expect(ledger.expenses, 80);
      expect(ledger.income, 500);
      expect(ledger.balance, 420);
    });

    test('ranks categories', () {
      final ledger = Ledger([
        record(-30, bus, DateTime(2026, 5, 1)),
        record(-100, food, DateTime(2026, 5, 1)),
        record(-5, bus, DateTime(2026, 5, 2)),
      ], const {});
      final totals = categoryTotals(
        ledger,
        ledger.expenseRecords,
        expense: true,
      );
      expect([for (final t in totals) t.total], [100, 35]);
    });
  });

  group('monthly budget', () {
    Budget budget({
      List<String>? categories,
      bool archived = false,
      RecurrentPeriod period = RecurrentPeriod.EveryMonth,
    }) => Budget(
      name: 'b',
      targetAmount: 3000,
      budgetType: BudgetType.expense,
      startDate: DateTime(2026, 1),
      recurrentPeriod: period,
      categoryNames: categories,
      isArchived: archived,
    );

    test('only an active, unfiltered, monthly budget is used', () {
      final match = budget();
      expect(
        monthlyBudgetOf([
          budget(categories: ['Food']),
          budget(archived: true),
          budget(period: RecurrentPeriod.EveryWeek),
          match,
        ]),
        same(match),
      );
      expect(monthlyBudgetOf([budget(archived: true)]), isNull);
    });

    test('splits what is left over the remaining days, today included', () {
      final status = MonthlyBudget(
        budget: budget(),
        spent: 2000,
        cycle: BudgetCycle(DateTime(2026, 12), DateTime(2026, 12, 31)),
        now: DateTime(2026, 12, 22, 23),
      );
      expect(status.daysLeft, 10);
      expect(status.left, 1000);
      expect(status.perDay, 100);
    });

    test('usual spending skips months without records', () {
      final ledger = Ledger([
        record(-100, food, DateTime(2026, 9, 3)),
        record(-300, food, DateTime(2026, 11, 3)),
      ], const {});
      UsualSpending? usual(Ledger ledger) =>
          UsualSpending.of(ledger, const {}, DateTime(2026, 12, 9), 1);
      expect(usual(ledger)!.perMonth, 200);
      expect(usual(Ledger([], const {})), isNull);
    });

    test('slider moves in round steps with room above', () {
      for (final amount in [0.0, 12.0, 999.0, 30000.0, 2500000.0]) {
        final range = budgetSliderRange(current: amount, usual: amount);
        final steps = range.max / range.step;
        expect(range.max, greaterThan(amount));
        expect(steps, closeTo(steps.roundToDouble(), 1e-9));
        expect(steps, lessThanOrEqualTo(126));
      }
      expect(budgetSliderRange(current: 0).step, 500);
    });
  });

  test('frequent records need to repeat', () {
    final day = DateTime(2026, 5, 1);
    final found = frequentRecords([
      for (var i = 0; i < 3; i++) record(-65, food, day, title: 'Coffee'),
      record(-900, food, day, title: 'Party'),
    ]);
    expect(found, hasLength(1));
    expect(found.single.title, 'Coffee');
  });
}
