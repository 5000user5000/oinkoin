import 'package:collection/collection.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/sticker-catalog.dart';

/// Shares of one symbol, with the moving-average cost.
class Holding {
  Holding(this.stock);

  final Stock stock;
  double shares = 0;

  /// Cost of the shares still held, commissions included.
  double cost = 0;

  /// Gained or lost by selling, after commissions and tax.
  double realized = 0;

  double get averageCost => shares <= 0 ? 0 : cost / shares;

  /// Without a price the shares count at their cost.
  double get value =>
      stock.price == null ? cost : toCents(stock.price! * shares);
  double get gain => toCents(value - cost);

  /// Applies [trade]; false when it sells more than there is.
  bool _apply(Trade trade) {
    if (trade.shares <= 0) return false;
    if (trade.side == TradeSide.sell) {
      if (trade.shares > shares + 1e-9) return false;
      final all = trade.shares >= shares - 1e-9;
      final sold = all ? cost : toCents(averageCost * trade.shares);
      realized = toCents(realized + trade.cash - sold);
      cost = all ? 0 : toCents(cost - sold);
      shares = all ? 0 : shares - trade.shares;
    } else {
      cost = toCents(cost + trade.shares * trade.price + trade.fees);
      shares += trade.shares;
    }
    return true;
  }
}

/// Holdings, realized results and dividends.
class Portfolio {
  Portfolio._(this.trades, this._all, this.isValid, this._dividends);

  /// In the order they happened.
  final List<Trade> trades;
  final List<Holding> _all;

  /// False when some sale has more shares than were held at that time.
  final bool isValid;
  final List<({int year, int month, String? symbol, double amount})> _dividends;

  factory Portfolio.of(Iterable<FinanceItem> items, Ledger ledger) {
    final (trades, holdings, valid) = _replay(items);
    return Portfolio._(trades, holdings, valid, [
      for (final record in ledger.incomeRecords)
        if (isDividend(record))
          (
            year: record.dateTime.year,
            month: record.dateTime.month,
            symbol: Allocation.stockOf(record.allocation),
            amount: toCents(ledger.valueOf(record)),
          ),
    ]);
  }

  static (List<Trade>, List<Holding>, bool) _replay(
    Iterable<FinanceItem> items,
  ) {
    // Stable, so trades of one day keep the order of entry.
    final trades = items.whereType<Trade>().toList();
    mergeSort(
      trades,
      compare: (a, b) => switch (a.day.compareTo(b.day)) {
        0 => a.position.compareTo(b.position),
        final byDay => byDay,
      },
    );
    final holdings = {
      for (final stock in items.whereType<Stock>()) stock.id: Holding(stock),
    };
    var valid = true;
    for (final trade in trades) {
      final holding = holdings.putIfAbsent(
        trade.symbol,
        () => Holding(Stock(trade.symbol)),
      );
      if (!holding._apply(trade)) valid = false;
    }
    return (trades, holdings.values.toList(), valid);
  }

  /// Whether [items] could have happened: nothing sold before it was bought.
  static bool isPossible(Iterable<FinanceItem> items) => _replay(items).$3;

  /// Linked to a stock, or entered in a category that shows the dividend
  /// picture or is called that.
  static bool isDividend(Record record) {
    if (Allocation.stockOf(record.allocation) != null) return true;
    final category = record.category;
    if (category == null) return false;
    return StickerCatalog.shownBy(category) == 'dividend' ||
        const ['股息', '股利', '配息', 'dividend'].any(
          (word) => (category.name ?? '').toLowerCase().contains(word),
        );
  }

  /// Shares still held, most valuable first.
  late final List<Holding> holdings =
      _all.where((holding) => holding.shares > 0).toList()
        ..sort((a, b) => b.value.compareTo(a.value));

  double _sum(Iterable<Holding> of, double Function(Holding) value) =>
      toCents(of.fold(0, (sum, holding) => sum + value(holding)));

  late final double value = _sum(holdings, (h) => h.value);
  late final double cost = _sum(holdings, (h) => h.cost);
  late final double gain = toCents(value - cost);
  late final double realized = _sum(_all, (h) => h.realized);
  late final double etfValue = _sum(
    holdings.where((h) => h.stock.isEtf),
    (h) => h.value,
  );
  double get stockValue => toCents(value - etfValue);

  /// Closing day of the oldest price in use.
  DateTime? get pricedOn => holdings
      .map((holding) => holding.stock.pricedOn)
      .nonNulls
      .sorted((a, b) => a.compareTo(b))
      .firstOrNull;

  double dividendsIn(int year, {int? month}) => toCents(
    _dividends
        .where((d) => d.year == year && (month == null || d.month == month))
        .fold(0, (sum, d) => sum + d.amount),
  );
  late final double dividends = toCents(
    _dividends.fold(0, (sum, d) => sum + d.amount),
  );

  /// Dividends of [year] per symbol, largest first; null is "not linked".
  List<({String? symbol, double amount, int times})> dividendsBySymbol(
    int year,
  ) {
    final groups = groupBy(
      _dividends.where((d) => d.year == year),
      (d) => d.symbol,
    );
    return [
      for (final MapEntry(:key, :value) in groups.entries)
        (
          symbol: key,
          amount: toCents(value.fold(0, (sum, d) => sum + d.amount)),
          times: value.length,
        ),
    ]..sort((a, b) {
      if ((a.symbol == null) != (b.symbol == null)) {
        return a.symbol == null ? 1 : -1;
      }
      return b.amount.compareTo(a.amount);
    });
  }

  /// Unrealized, realized and dividends together.
  double get totalResult => toCents(gain + realized + dividends);
}
