import 'package:collection/collection.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/finance/portfolio.dart';
import 'package:piggybank/finance/stock-prices.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';

/// Loads and changes the savings, funds, goals and holdings of the active
/// profile. Every change is one database transaction.
abstract final class FinanceService {
  static Future<int> _profile() async =>
      ProfileService.instance.activeProfileId ??
      (await ServiceConfig.database.getDefaultProfile())!.id!;

  static Future<List<FinanceItem>> items() async =>
      ServiceConfig.database.getFinanceItems(profileId: await _profile());

  static Future<void> _change(FinanceChange change) async =>
      ServiceConfig.database.changeFinance(change, profileId: await _profile());

  static Future<void> save(List<FinanceItem> items) =>
      _change(FinanceChange(save: items));

  /// Reads everything, books what is due (see [FinanceSummary.settlement])
  /// and notes newly reached milestones.
  static Future<FinanceSummary> load({DateTime? now}) async {
    final database = ServiceConfig.database;
    final profileId = await _profile();
    final (items, records, wallets, budget) = await (
      database.getFinanceItems(profileId: profileId),
      database.getAllRecords(profileId: profileId),
      database.getAllWallets(profileId: profileId),
      MonthlyBudget.load(),
    ).wait;
    final ledger = Ledger(records, buildWalletCurrencyMap(wallets));
    FinanceSummary summarize(List<FinanceItem> items) => FinanceSummary(
      items: items,
      ledger: ledger,
      now: now ?? DateTime.now(),
      monthStartDay: getHomepageRecordsMonthStartDay(),
      budgetTarget: budget.target,
      budgetLeft: budget.budget == null ? 0 : budget.left,
    );

    var summary = summarize(items);
    final due = summary.settlement();
    if (due.save.isNotEmpty || due.delete.isNotEmpty) {
      await database.changeFinance(
        FinanceChange(save: due.save, delete: due.delete, keepExisting: true),
        profileId: profileId,
      );
      summary = summarize(await database.getFinanceItems(profileId: profileId));
    }
    final reached = summary.newlyReached;
    if (reached.isNotEmpty) {
      for (final milestone in reached) {
        milestone.reachedOn = summary.today;
      }
      await database.changeFinance(
        FinanceChange(save: reached),
        profileId: profileId,
      );
    }
    return summary;
  }

  /// Sets the deposits to [amount] as of now. A difference with what was
  /// followed so far lands in general savings, the part without a purpose.
  static Future<void> setCash(FinanceSummary summary, double amount) => save([
    SavingsAccount(
      base: summary.baseFor(amount),
      since: summary.today,
      checkedOn: summary.today,
      monthlyIncome: summary.monthlyIncome,
    ),
  ]);

  /// Saves [fund]. [categories] are the ones it pays for from now on.
  static Future<void> saveFund(
    FinanceSummary summary,
    Fund fund, {
    required Set<String> categories,
    double? monthly,
  }) async {
    final settle = <FundSettlement>[];
    final changed = <Fund>[fund];
    void unlink(Fund from, String category) {
      from.categories.remove(category);
      settle.add((
        fundId: from.id,
        category: category,
        allocation: Allocation.fund(from.id),
      ));
    }

    for (final category in fund.categories.keys.toList()) {
      if (!categories.contains(category)) unlink(fund, category);
    }
    // A category has one payer.
    for (final other in summary.funds.map((status) => status.fund)) {
      if (other.id == fund.id) continue;
      for (final category in categories) {
        if (!other.categories.containsKey(category)) continue;
        unlink(other, category);
        if (!changed.contains(other)) changed.add(other);
      }
    }
    for (final category in categories) {
      fund.categories.putIfAbsent(category, () => summary.today);
    }
    if (monthly != null) setMonthly(fund, monthly, summary.today);
    await _change(FinanceChange(save: changed, settle: settle));
  }

  /// Changes the monthly amount; months before it was set are never filled in.
  static void setMonthly(Fund fund, double amount, DateTime today) {
    if (fund.monthly <= 0 && amount > 0) fund.monthlyFrom = today;
    fund.monthly = toCents(amount);
  }

  /// Removes [fund]. Its money is general savings again, and the entries it
  /// paid stay outside the budget.
  static Future<void> deleteFund(FinanceSummary summary, Fund fund) => _change(
    FinanceChange(
      settle: [
        (fundId: fund.id, category: null, allocation: Allocation.savings),
      ],
      delete: [
        fund.id,
        for (final move in summary.moves)
          if (move.fundId == fund.id) move.id,
      ],
      save: [
        for (final wish in summary.items.whereType<Wish>())
          if (wish.fundId == fund.id) wish..fundId = null,
      ],
    ),
  );

  /// Moves [amount] from general savings into [fund], or back when negative.
  /// It is neither income nor an expense.
  static Future<void> move(FinanceSummary summary, Fund fund, double amount) =>
      save([
        // The emergency fund exists from the first deposit on.
        if (summary.fund(fund.id) == null) fund,
        FundMove(
          FinanceItem.newId(),
          fundId: fund.id,
          amount: toCents(amount),
          day: summary.today,
        ),
      ]);

  /// Saves the monthly plan. The budget counts at once; the rest from the next
  /// salary on. A [budget] of zero leaves the budget as it is.
  static Future<void> savePlan(
    FinanceSummary summary, {
    required double income,
    required double budget,
    required Map<Fund, double> monthly,
  }) async {
    final account =
        summary.account ??
        SavingsAccount(
          base: null,
          since: summary.today,
          checkedOn: summary.today,
        );
    final previous = account.monthlyIncome;
    account.monthlyIncome = toCents(income);
    for (final MapEntry(key: fund, value: amount) in monthly.entries) {
      setMonthly(fund, amount, summary.today);
      if (previous == income) continue;
      // Another income decides differently which months had a salary, so it
      // must not reach back.
      final from = previous <= 0 ? summary.today : summary.month;
      if (fund.monthlyFrom.isBefore(from)) fund.monthlyFrom = from;
    }
    await _change(
      FinanceChange(
        save: [account, ...monthly.keys],
        budget: budget > 0
            ? (await MonthlyBudget.load()).withTarget(budget)
            : null,
      ),
    );
  }

  static Future<void> reorderWishes(List<Wish> ordered) {
    for (final (index, wish) in ordered.indexed) {
      wish.position = index;
    }
    return save(ordered);
  }

  static Future<void> delete(FinanceItem item) =>
      _change(FinanceChange(delete: [item.id]));

  /// Position that puts a new item of the same kind last.
  static int lastPosition(Iterable<FinanceItem> items) =>
      items.fold(-1, (last, item) => item.position > last ? item.position : last) +
      1;

  /// Adds [trade]; false when it would sell shares that were not held.
  static Future<bool> addTrade(FinanceSummary summary, Trade trade) async {
    trade.position = lastPosition(summary.portfolio.trades);
    final known = summary.items.whereType<Stock>().any(
      (stock) => stock.id == trade.symbol,
    );
    final added = [if (!known) Stock(trade.symbol), trade];
    if (!Portfolio.isPossible([...summary.items, ...added])) return false;
    await save(added);
    return true;
  }

  /// Removes [trade]; false when a later sale depends on it.
  static Future<bool> deleteTrade(FinanceSummary summary, Trade trade) async {
    final rest = summary.items.whereNot((item) => item.id == trade.id);
    if (!Portfolio.isPossible(rest)) return false;
    await delete(trade);
    return true;
  }

  /// Downloads closing prices, only when the user asks. Returns how many
  /// holdings got a price.
  static Future<int> updatePrices(
    FinanceSummary summary, {
    StockPrices prices = const StockPrices(),
  }) async {
    final stocks = [for (final h in summary.portfolio.holdings) h.stock];
    final quotes = await prices.fetch({for (final stock in stocks) stock.id});
    final updated = <Stock>[];
    for (final stock in stocks) {
      final quote = quotes[stock.id];
      if (quote == null) continue;
      stock
        ..price = quote.price
        ..pricedOn = quote.day
        ..name = quote.name;
      updated.add(stock);
    }
    if (updated.isNotEmpty) await save(updated);
    return updated.length;
  }
}
