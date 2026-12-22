import 'package:collection/collection.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/budget-type.dart';
import 'package:piggybank/models/budget.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/recurrent-period.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';

/// The budget shown on the home page: the first active one that covers every
/// expense and starts over each month. It is an ordinary [Budget], so the
/// budgets page, widgets and backups treat it like any other.
Budget? monthlyBudgetOf(Iterable<Budget> budgets) => budgets.firstWhereOrNull(
  (b) =>
      !b.isArchived &&
      b.budgetType == BudgetType.expense &&
      b.recurrentPeriod == RecurrentPeriod.EveryMonth &&
      b.categoryNames.isEmpty &&
      b.tags.isEmpty &&
      b.legacyExcludedTags.isEmpty &&
      b.walletIds.isEmpty,
);

/// What the home page says about the current month.
class MonthlyBudget {
  const MonthlyBudget({
    required this.budget,
    required this.spent,
    required this.cycle,
    required this.now,
    this.paidElsewhere = 0,
  });

  /// Null until the user sets one.
  final Budget? budget;
  final double spent;
  final BudgetCycle cycle;
  final DateTime now;

  /// Spent this month from funds or savings, outside the budget.
  final double paidElsewhere;

  double get target => budget?.targetAmount ?? 0;
  double get left => target - spent;
  double get usedShare => target <= 0 ? 0 : spent / target;

  /// Days that still can use the budget, today included.
  int get daysLeft {
    final end = DateTime.utc(cycle.end.year, cycle.end.month, cycle.end.day);
    final today = DateTime.utc(now.year, now.month, now.day);
    return end.difference(today).inDays + 1;
  }

  double get perDay => left <= 0 || daysLeft <= 0 ? 0 : left / daysLeft;

  static Future<MonthlyBudget> load() async {
    final database = ServiceConfig.database;
    final profileId = ProfileService.instance.activeProfileId;
    final now = DateTime.now();
    final budget = ServiceConfig.budgetsEnabled
        ? monthlyBudgetOf(await database.getBudgets(profileId: profileId))
        : null;
    final cycle = budget?.currentCycle(now) ?? _cycleOf(now);
    final (records, wallets) = await (
      getRecordsByInterval(
        database,
        cycle.start,
        DateTime(cycle.end.year, cycle.end.month, cycle.end.day, 23, 59, 59),
        profileId: profileId,
      ),
      database.getAllWallets(profileId: profileId),
    ).wait;
    final currencies = buildWalletCurrencyMap(wallets);
    // Same calculation as the budgets page, so both always agree.
    final spent = budget == null
        ? Ledger(records, currencies).expenses
        : budgetProgressAmount(
            budget,
            matchingBudgetRecords(budget, records.whereType<Record>(), cycle),
            currencies,
          );
    final elsewhere = Ledger(
      records.where((r) => r != null && !r.usesBudget),
      currencies,
    ).expenses;
    return MonthlyBudget(
      budget: budget,
      spent: spent,
      cycle: cycle,
      now: now,
      paidElsewhere: budget == null ? 0 : toCents(elsewhere),
    );
  }

  static BudgetCycle _cycleOf(DateTime day) {
    final dates = calculateMonthCycle(day, getHomepageRecordsMonthStartDay());
    return BudgetCycle(dates.first, dates.last);
  }

  /// What everyday life costs per month (see [UsualSpending]). Null when there
  /// is no history.
  static Future<double?> usualSpending() async {
    final database = ServiceConfig.database;
    final startDay = getHomepageRecordsMonthStartDay();
    final today = dayOf(DateTime.now());
    final month = monthOf(today, startDay);
    final (ledger, items) = await (
      Ledger.load(DateTime(month.year, month.month - 7, month.day), today),
      database.getFinanceItems(
        profileId: ProfileService.instance.activeProfileId,
      ),
    ).wait;
    return UsualSpending.of(
      ledger,
      fundCategories(items),
      today,
      startDay,
    )?.perMonth;
  }

  /// The budget to store for [target]: the existing one, or a new one.
  Budget withTarget(double target) =>
      (budget?..targetAmount = target) ??
      Budget(
        name: 'Monthly budget'.i18n,
        targetAmount: target,
        budgetType: BudgetType.expense,
        startDate: cycle.start,
        recurrentPeriod: RecurrentPeriod.EveryMonth,
        profileId: ProfileService.instance.activeProfileId,
      );

  Future<void> save(double target) async {
    final database = ServiceConfig.database;
    final changed = withTarget(target);
    changed.id == null
        ? await database.addBudget(changed)
        : await database.updateBudget(changed);
  }
}

/// Slider bounds for a budget: a round step, and room above both the current
/// target and what the user usually spends.
({double max, double step}) budgetSliderRange({
  required double current,
  double? usual,
}) {
  final reach = [
    current * 1.6,
    (usual ?? 0) * 2,
    if (current <= 0 && (usual ?? 0) <= 0) 60000.0,
  ].max;
  // 1, 2 or 5 times a power of ten, so that the slider has 50 to 125 steps.
  var step = 1.0;
  final factors = [2.0, 2.5, 2.0];
  for (var i = 0; reach / step > 125; i++) {
    step *= factors[i % 3];
  }
  return (max: (reach / step).ceil() * step, step: step);
}
