import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/finance/portfolio.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/ledger-query.dart';

/// First day of the month [day] belongs to; months can start on any day.
DateTime monthOf(DateTime day, int startDay) =>
    dayOf(calculateMonthCycle(dayOf(day), startDay).first);

DateTime nextMonth(DateTime month, int startDay) =>
    // 35 days later is always inside the next month.
    monthOf(DateTime(month.year, month.month, month.day + 35), startDay);

/// A change of one fund, as listed on its page.
typedef FundEvent = ({
  DateTime day,
  double amount,
  Record? record,
  FundMove? move,
});

class FundStatus {
  FundStatus(this.fund, this.events, this.balance);

  final Fund fund;

  /// Oldest first.
  final List<FundEvent> events;
  final double balance;

  /// Months until [amount] is reached; 0 is now, null is never.
  int? monthsUntil(double amount) {
    final missing = toCents(amount - balance);
    if (missing <= 0) return 0;
    if (fund.monthly <= 0) return null;
    // A fund that starts over never holds more than one month.
    if (fund.resets) return amount <= fund.monthly ? 1 : null;
    return (missing / fund.monthly).ceil();
  }

  int? get monthsUntilTarget =>
      fund.target == null ? null : monthsUntil(fund.target!);

  /// Replays [moves] and [records] up to [until].
  ///
  /// A fund never goes below zero: general savings covers what is missing, so
  /// the next deposit counts in full.
  static FundStatus replay(
    Fund fund,
    Iterable<FundMove> moves,
    Ledger ledger,
    DateTime until,
  ) {
    final source = Allocation.fund(fund.id);
    final events =
        <FundEvent>[
          for (final move in moves)
            if (move.fundId == fund.id && !move.day.isAfter(until))
              (day: move.day, amount: move.amount, record: null, move: move),
          for (final record in ledger.records)
            if (record.paidFrom == source &&
                !dayOf(record.dateTime).isAfter(until))
              (
                day: dayOf(record.dateTime),
                amount: toCents(ledger.valueOf(record)),
                record: record,
                move: null,
              ),
        ]..sortByCompare(
          (event) => event,
          (a, b) => switch (a.day.compareTo(b.day)) {
            0 => _rank(a).compareTo(_rank(b)),
            final byDay => byDay,
          },
        );
    var balance = 0.0;
    for (final event in events) {
      balance = math.max(0, toCents(balance + event.amount));
    }
    return FundStatus(fund, events, balance);
  }

  /// Order within a day: money in, money out, then the end of the month.
  static int _rank(FundEvent event) =>
      event.move?.reason == MoveReason.release
      ? 2
      : event.amount >= 0
      ? 0
      : 1;
}

class WishStatus {
  const WishStatus({
    required this.wish,
    required this.payer,
    required this.available,
    required this.ahead,
    required this.monthly,
    required this.months,
  });

  final Wish wish;

  /// Null when general savings pays.
  final Fund? payer;

  /// What the source holds now, for all of its wishes.
  final double available;

  /// Price of the wishes that come first from the same source.
  final double ahead;

  /// What the source gains every month.
  final double monthly;

  /// Months until it is affordable; 0 is now, null is unknown.
  final int? months;

  double get missing => math.max(0, toCents(ahead + wish.price - available));
  double get progress => wish.price <= 0
      ? 1
      : ((available - ahead) / wish.price).clamp(0, 1).toDouble();
}

/// Everything the finance pages show, computed from the entries and the
/// finance items. It has no state of its own: the same data always gives the
/// same numbers.
class FinanceSummary {
  FinanceSummary({
    required Iterable<FinanceItem> items,
    required this.ledger,
    required this.now,
    this.monthStartDay = 1,
    this.budgetTarget = 0,
    this.budgetLeft = 0,
  }) : items = items.toList();

  final List<FinanceItem> items;

  /// All entries of the profile.
  final Ledger ledger;
  final DateTime now;
  final int monthStartDay;

  /// The monthly budget, and what is left of it (negative when exceeded).
  final double budgetTarget;
  final double budgetLeft;

  late final DateTime today = dayOf(now);
  late final DateTime month = monthOf(today, monthStartDay);

  late final SavingsAccount? account = items
      .whereType<SavingsAccount>()
      .firstOrNull;
  late final List<FundMove> moves = items.whereType<FundMove>().toList();

  late final List<FundStatus> _allFunds = [
    for (final fund in items.whereType<Fund>())
      FundStatus.replay(fund, moves, ledger, today),
  ];
  late final List<FundStatus> funds = [
    for (final status in _allFunds)
      if (!status.fund.isReserve) status,
  ];
  late final FundStatus? reserve = _allFunds.firstWhereOrNull(
    (status) => status.fund.isReserve,
  );
  double get reserveBalance => reserve?.balance ?? 0;

  FundStatus? fund(String? id) =>
      _allFunds.firstWhereOrNull((status) => status.fund.id == id);

  /// Entries and trades between two days, both included, as a change of the
  /// deposits.
  double _flow(DateTime from, DateTime to) {
    bool inRange(DateTime day) => !day.isBefore(from) && !day.isAfter(to);
    var sum = 0.0;
    for (final record in ledger.records) {
      if (inRange(dayOf(record.dateTime))) sum += ledger.valueOf(record);
    }
    for (final trade in portfolio.trades) {
      if (inRange(trade.day)) sum += trade.cash;
    }
    return toCents(sum);
  }

  /// All deposits today.
  late final double cash = switch (account?.base) {
    null => 0,
    final base => toCents(base + _flow(account!.since, today)),
  };

  /// Whether the user entered the deposits.
  bool get isTracking => account?.base != null;

  /// The account base that makes [cash] equal [amount] today.
  double baseFor(double amount) => toCents(amount - _flow(today, today));

  /// Budget expenses already entered for later this month. They are still in
  /// the bank, but no longer free.
  late final double upcoming = budgetTarget <= 0
      ? 0
      : toCents(
          ledger.expenseRecords.fold(0, (sum, record) {
            final day = dayOf(record.dateTime);
            final counts =
                record.usesBudget &&
                day.isAfter(today) &&
                day.isBefore(nextMonth(month, monthStartDay));
            return counts ? sum - ledger.valueOf(record) : sum;
          }),
        );

  double get spendable => math.max(0, toCents(budgetLeft));
  late final double inFunds = toCents(
    funds.fold(0, (sum, status) => sum + status.balance),
  );

  /// General savings: the deposits that have no other purpose. Negative when
  /// more was handed out than there is.
  late final double savings = toCents(
    cash - spendable - math.max(0, upcoming) - inFunds - reserveBalance,
  );

  // The plan.

  double get monthlyIncome => account?.monthlyIncome ?? 0;
  double get intoFunds =>
      toCents(funds.fold(0, (sum, status) => sum + status.fund.monthly));
  double get intoReserve => reserve?.fund.monthly ?? 0;

  /// What is left for general savings each month.
  double get intoSavings => toCents(
    monthlyIncome - budgetTarget - intoFunds - intoReserve,
  );

  // Usual spending.

  late final UsualSpending? usual = UsualSpending.of(
    ledger,
    fundCategories(items),
    today,
    monthStartDay,
  );

  /// Months of usual spending the emergency fund covers.
  double? get reserveMonths => _monthsOf(reserveBalance);
  double? get reserveTarget => usual == null
      ? null
      : toCents(usual!.perMonth * (reserve?.fund.targetMonths ?? 6));
  int? get monthsUntilReserve => reserveTarget == null
      ? null
      : (reserve ?? FundStatus(Fund.reserve(today), const [], 0)).monthsUntil(
          reserveTarget!,
        );

  double? _monthsOf(double amount) {
    final perMonth = usual?.perMonth ?? 0;
    return perMonth <= 0 ? null : math.max(0, amount) / perMonth;
  }

  // Wishes.

  late final List<WishStatus> wishes = _planWishes();
  List<Wish> get boughtWishes => [
    for (final wish in items.whereType<Wish>())
      if (wish.boughtOn != null) wish,
  ];

  /// Wishes with the same source share its money: the first one comes first.
  List<WishStatus> _planWishes() {
    final ahead = <String?, double>{};
    return [
      for (final wish in items.whereType<Wish>())
        if (wish.boughtOn == null)
          () {
            final payer = fund(wish.fundId);
            final first = ahead[payer?.fund.id] ?? 0;
            ahead[payer?.fund.id] = first + wish.price;
            final available = payer?.balance ?? math.max(0.0, savings);
            final monthly = payer?.fund.monthly ?? intoSavings;
            return WishStatus(
              wish: wish,
              payer: payer?.fund,
              available: available,
              ahead: first,
              monthly: monthly,
              months: payer != null
                  ? payer.monthsUntil(first + wish.price)
                  : monthsToSave(first + wish.price - available, monthly),
            );
          }(),
    ];
  }

  static int? monthsToSave(double missing, double monthly) {
    if (toCents(missing) <= 0) return 0;
    return monthly <= 0 ? null : (toCents(missing) / monthly).ceil();
  }

  // Assets.

  late final Portfolio portfolio = Portfolio.of(items, ledger);
  late final List<OtherAsset> otherAssets = items
      .whereType<OtherAsset>()
      .toList();
  late final double totalAssets = toCents(
    cash +
        portfolio.value +
        otherAssets.fold(0, (sum, asset) => sum + asset.value),
  );

  /// Months everything together would last without any income.
  double? get monthsCovered => _monthsOf(totalAssets);

  // Where a period's balance went.

  /// Splits [balance], the income minus the expenses between two days, over
  /// the purposes. The parts always add up to it.
  ({double budget, double savings, double funds, double reserve}) destinations(
    DateTime from,
    DateTime to,
    double balance,
  ) {
    final before = DateTime(from.year, from.month, from.day - 1);
    final end = to.isAfter(today) ? today : dayOf(to);
    double change(FundStatus status) => toCents(
      FundStatus.replay(status.fund, moves, ledger, end).balance -
          FundStatus.replay(status.fund, moves, ledger, before).balance,
    );
    final intoFunds = toCents(
      funds.fold(0, (sum, status) => sum + change(status)),
    );
    final intoReserve = reserve == null ? 0.0 : change(reserve!);
    // Only the running month still has budget to spend.
    final budget = !from.isAfter(month) && !to.isBefore(today)
        ? spendable
        : 0.0;
    return (
      budget: budget,
      savings: toCents(balance - budget - intoFunds - intoReserve),
      funds: intoFunds,
      reserve: intoReserve,
    );
  }

  // Milestones.

  List<Milestone> get milestones => items.whereType<Milestone>().toList();

  /// Null for the ones the user decides.
  double? progressOf(Milestone milestone) => switch (milestone.goal) {
    MilestoneGoal.assets => totalAssets,
    MilestoneGoal.reserve => reserveMonths ?? 0,
    MilestoneGoal.dividends => portfolio.dividendsIn(today.year),
    MilestoneGoal.custom => null,
  };

  List<Milestone> get newlyReached => [
    for (final milestone in milestones)
      if (milestone.reachedOn == null &&
          milestone.target > 0 &&
          (progressOf(milestone) ?? -1) >= milestone.target)
        milestone,
  ];

  /// Moves that are due: the monthly amounts once the salary arrived, and the
  /// leftovers of funds that start over. Applying them twice changes nothing,
  /// because each has a fixed id.
  FinanceChange settlement() {
    final save = <FundMove>[];
    final delete = <String>[];
    final known = {for (final move in moves) move.id};
    if (monthlyIncome > 0) {
      final paydays = _paydays();
      for (final status in _allFunds) {
        final fund = status.fund;
        final thisMonth = FundMove.planId(fund.id, month);
        if (known.contains(thisMonth) && !paydays.containsKey(month)) {
          // The salary entry was removed or corrected.
          delete.add(thisMonth);
        }
        if (fund.monthly <= 0) continue;
        for (final MapEntry(key: month, value: day) in paydays.entries) {
          final id = FundMove.planId(fund.id, month);
          if (known.contains(id) || day.isBefore(fund.monthlyFrom)) continue;
          save.add(
            FundMove(
              id,
              fundId: fund.id,
              amount: toCents(fund.monthly),
              day: day,
              reason: MoveReason.plan,
            ),
          );
        }
      }
    }
    for (final status in _allFunds) {
      final from = status.fund.resetsFrom;
      if (from == null) continue;
      final own = [...moves, ...save]
        ..removeWhere((move) => move.fundId != status.fund.id);
      for (
        var start = monthOf(from, monthStartDay);
        start.isBefore(month);
        start = nextMonth(start, monthStartDay)
      ) {
        final id = FundMove.releaseId(status.fund.id, start);
        if (known.contains(id)) continue;
        final end = nextMonth(start, monthStartDay);
        final lastDay = DateTime(end.year, end.month, end.day - 1);
        final left = FundStatus.replay(
          status.fund,
          own,
          ledger,
          lastDay,
        ).balance;
        final release = FundMove(
          id,
          fundId: status.fund.id,
          // Also stored when nothing is left: the month is closed, so a later
          // correction does not take money out of it.
          amount: -left,
          day: lastDay,
          reason: MoveReason.release,
        );
        own.add(release);
        save.add(release);
      }
    }
    return FinanceChange(save: save, delete: delete);
  }

  /// The day each month reached half of the planned income. Smaller amounts,
  /// such as interest at the start of a month, are not the salary.
  Map<DateTime, DateTime> _paydays() {
    final records = ledger.incomeRecords.toList()
      ..sortBy((record) => record.utcDateTime);
    final sums = <DateTime, double>{};
    final days = <DateTime, DateTime>{};
    for (final record in records) {
      final day = dayOf(record.dateTime);
      if (day.isAfter(today)) continue;
      final month = monthOf(day, monthStartDay);
      final sum = (sums[month] ?? 0) + ledger.valueOf(record);
      sums[month] = sum;
      if (sum >= monthlyIncome / 2) days.putIfAbsent(month, () => day);
    }
    // Refunds or corrections later in the month can undo it.
    days.removeWhere((month, _) => sums[month]! < monthlyIncome / 2);
    return days;
  }
}

/// Categories that some fund pays for now.
Set<String> fundCategories(Iterable<FinanceItem> items) => {
  for (final fund in items.whereType<Fund>()) ...fund.categories.keys,
};

/// Everyday spending of a month: what the budget pays, averaged over the last
/// six finished months that have entries. Categories paid by a fund are left
/// out for all of them, so linking one does not leave a half-changed average.
class UsualSpending {
  const UsualSpending._(this.perMonth, this.months, this.categories);

  final double perMonth;
  final int months;

  /// Monthly average per category, largest first.
  final List<CategoryTotal> categories;

  static UsualSpending? of(
    Ledger ledger,
    Set<String> fundCategories,
    DateTime today,
    int monthStartDay,
  ) {
    final current = monthOf(today, monthStartDay);
    final first = monthOf(
      DateTime(current.year, current.month - 6, current.day + 3),
      monthStartDay,
    );
    final months = <DateTime>{};
    final records = <Record>[];
    for (final record in ledger.expenseRecords) {
      final day = dayOf(record.dateTime);
      if (day.isBefore(first) || !day.isBefore(current)) continue;
      months.add(monthOf(day, monthStartDay));
      if (record.usesBudget &&
          !fundCategories.contains(record.category?.name)) {
        records.add(record);
      }
    }
    if (months.isEmpty) return null;
    final categories = [
      for (final (:category, :total) in categoryTotals(
        ledger,
        records,
        expense: true,
      ))
        (category: category, total: toCents(total / months.length)),
    ];
    final sum = records.fold(0.0, (sum, r) => sum - ledger.valueOf(r));
    return UsualSpending._(
      toCents(sum / months.length),
      months.length,
      categories,
    );
  }
}
