import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/page-actions.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/finance/portfolio.dart';
import 'package:piggybank/finance/stock-prices.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/statistics/insight-widgets.dart';
import 'package:piggybank/records/components/period-panel.dart';
import 'package:piggybank/theme/astra-colors.dart';

enum _View { holdings, dividends, results }

/// Shares: what they are worth, what they paid, and what they earned.
class StocksPage extends StatefulWidget {
  const StocksPage({
    super.key,
    this.load = FinanceService.load,
    this.prices = const StockPrices(),
  });

  /// Replaced in tests.
  final Future<FinanceSummary> Function() load;
  final StockPrices prices;

  @override
  State<StocksPage> createState() => _StocksPageState();
}

class _StocksPageState extends State<StocksPage> {
  static final _logger = Logger.withContext('StocksPage');

  /// The lists change once a day. Kept while the app runs, so repeated taps do
  /// not use the network again.
  static DateTime? _updatedAt;
  static const _pause = Duration(hours: 1);

  _View _view = _View.holdings;
  FinanceSummary? _summary;
  bool _failed = false;
  bool _updating = false;

  /// Until the user picks one, the latest month that had dividends.
  int? _pickedMonth;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final summary = await widget.load();
      if (mounted) setState(() => _summary = summary);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not load the holdings');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(Widget sheet) async {
    final changed = await showFinanceSheet<bool>(context, sheet);
    if (mounted && (changed ?? false)) await _reload();
  }

  Future<void> _update(FinanceSummary summary) async {
    if (_updating) return;
    final last = _updatedAt;
    final holdings = summary.portfolio.holdings;
    if (last != null &&
        DateTime.now().difference(last) < _pause &&
        holdings.every((holding) => holding.stock.pricedOn != null)) {
      return say(context, 'Prices were just updated.'.i18n);
    }
    setState(() => _updating = true);
    String message;
    try {
      final found = await FinanceService.updatePrices(
        summary,
        prices: widget.prices,
      );
      _updatedAt = DateTime.now();
      message = found == holdings.length
          ? 'Prices updated.'.i18n
          : '%s without a price. Tap a holding to enter it.'.i18n.fill([
              '${holdings.length - found}',
            ]);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not download prices');
      message = 'Could not get prices. The earlier ones are kept.'.i18n;
    }
    if (!mounted) return;
    setState(() => _updating = false);
    say(context, message);
    await _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('Stocks and ETFs'.i18n),
      actions: const [PrivacyButton(), SizedBox(width: 4)],
    ),
    body: ValueListenableBuilder<bool>(
      valueListenable: ServiceConfig.privacyModeHiddenNotifier,
      builder: (context, hidden, _) {
        final s = _summary;
        if (s == null) {
          return Center(
            child: _failed
                ? Text('Something went wrong'.i18n)
                : const CircularProgressIndicator(),
          );
        }
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  SegmentedPill<_View>(
                    options: {
                      _View.holdings: 'Holdings'.i18n,
                      _View.dividends: 'Dividends'.i18n,
                      _View.results: 'Results'.i18n,
                    },
                    selected: _view,
                    onSelected: (view) => setState(() => _view = view),
                  ),
                  const SizedBox(height: 14),
                  ...switch (_view) {
                    _View.holdings => _holdings(s),
                    _View.dividends => _dividends(s, hidden),
                    _View.results => _results(s),
                  },
                ],
              ),
            ),
            BottomActions(
              children: [
                FilledButton(
                  onPressed: () => _open(TradeForm(s)),
                  child: Text('Add a trade'.i18n),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _empty(String text) => FinanceCard(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: AstraColors.of(context).muted),
        ),
      ),
    ],
  );

  List<Widget> _holdings(FinanceSummary s) {
    final p = s.portfolio;
    final colors = AstraColors.of(context);
    return [
      HeroCard(
        label: 'Market value'.i18n,
        amount: shownMoney(p.value),
        note: 'Cost %s'.i18n.fill([shownMoney(p.cost)]),
      ),
      if (p.holdings.isEmpty)
        _empty('Tap the button below to register your first shares.'.i18n)
      else ...[
        FinanceCard(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.pricedOn == null
                            ? 'No prices yet'.i18n
                            : 'Closing price of %s'.i18n.fill([
                                shownDay(context, p.pricedOn!),
                              ]),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Goes online only when you tap.'.i18n,
                        style: TextStyle(fontSize: 13, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                AtEnd(
                  child: OutlinedButton(
                    onPressed: _updating ? null : () => _update(s),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: _updating
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            'Update prices'.i18n,
                            textAlign: TextAlign.center,
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
        FinanceCard(
          children: [
            Rows([
              for (final holding in p.holdings)
                MoneyRow(
                  title: holding.stock.label,
                  subtitle: [
                    '%s shares'.i18n.fill([shownShares(holding.shares)]),
                    'Average %s'.i18n.fill([_price(holding.averageCost)]),
                    if (holding.stock.price != null)
                      'Now %s'.i18n.fill([_price(holding.stock.price!)]),
                  ].join('\n'),
                  amount: shownMoney(holding.value),
                  note: holding.stock.price == null
                      ? 'No prices yet'.i18n
                      : '${signedMoney(holding.gain)}\n${_percent(holding.gain, holding.cost)}',
                  noteColor: holding.stock.price == null
                      ? null
                      : resultColor(context, holding.gain),
                  onTap: () => _open(HoldingSheet(s, holding)),
                ),
            ]),
          ],
        ),
      ],
      if (p.trades.isNotEmpty)
        FinanceCard(
          children: [
            CardTitle('Trades'.i18n),
            Rows([
              for (final trade in p.trades.reversed.take(30))
                MoneyRow(
                  title: '${sideName(trade.side)} ${trade.symbol}',
                  subtitle: '${shownDay(context, trade.day)} · ${'%s shares'.i18n.fill([shownShares(trade.shares)])}',
                  amount: shownMoney(trade.shares * trade.price),
                  onTap: () => _open(TradeSheet(s, trade)),
                ),
            ]),
          ],
        ),
    ];
  }

  List<Widget> _dividends(FinanceSummary s, bool hidden) {
    final p = s.portfolio;
    final year = s.today.year;
    final now = p.dividendsIn(year), before = p.dividendsIn(year - 1);
    final months = [
      for (var month = 1; month <= 12; month++) p.dividendsIn(year, month: month),
    ];
    final latest = months.lastIndexWhere((amount) => amount > 0);
    final month = _pickedMonth ?? (latest < 0 ? s.today.month - 1 : latest);
    final rows = p.dividendsBySymbol(year);
    String label(String symbol) =>
        s.items
            .whereType<Stock>()
            .where((stock) => stock.id == symbol)
            .firstOrNull
            ?.label ??
        symbol;
    return [
      HeroCard(
        label: 'Dividends this year'.i18n,
        amount: shownMoney(now),
        note: [
          if (before > 0)
            now >= before
                ? '%s more than last year'.i18n.fill([shownMoney(now - before)])
                : '%s less than last year'.i18n.fill([
                    shownMoney(before - now),
                  ]),
          if (p.cost > 0 && now > 0)
            'About %s of the cost'.i18n.fill([
              '${(now / p.cost * 100).toStringAsFixed(1)}%',
            ]),
        ].join('\n'),
      ),
      if (p.dividends <= 0)
        _empty('Enter dividends as income in a category such as Dividends, and they are counted here.'.i18n)
      else ...[
        FinanceCard(
          children: [
            CardTitle(
              '%s in %s'.i18n.fill([
                shownMoney(months[month]),
                shownMonth(context, month + 1 - DateTime.now().month),
              ]),
            ),
            TrendBars(
              values: hidden ? List.filled(12, 0) : months,
              labels: [for (var m = 1; m <= 12; m++) '$m'],
              valueLabels: [
                for (final value in months)
                  hidden ? '••' : compactAmount(context, value),
              ],
              selected: month,
              onSelected: (index) => setState(() => _pickedMonth = index),
            ),
          ],
        ),
        if (rows.isNotEmpty)
          FinanceCard(
            children: [
              Rows([
                for (final row in rows)
                  MoneyRow(
                    title: row.symbol == null
                        ? 'No stock chosen'.i18n
                        : label(row.symbol!),
                    subtitle: '%s times this year'.i18n.fill(['${row.times}']),
                    amount: shownMoney(row.amount),
                    note: '${(row.amount / math.max(now, .01) * 100).round()}%',
                  ),
              ]),
            ],
          ),
      ],
    ];
  }

  List<Widget> _results(FinanceSummary s) {
    final p = s.portfolio;
    Widget row(String title, String text, double value, [String? note]) =>
        MoneyRow(
          title: title,
          subtitle: text,
          amount: signedMoney(value),
          note: note,
          noteColor: resultColor(context, value),
        );
    return [
      HeroCard(
        label: 'Total result'.i18n,
        amount: signedMoney(p.totalResult),
        note: 'Dividends, commissions and tax included'.i18n,
      ),
      FinanceCard(
        children: [
          Rows([
            row(
              'Unrealized'.i18n,
              'Shares you still hold'.i18n,
              p.gain,
              _percent(p.gain, p.cost),
            ),
            row('Realized'.i18n, 'Gained or lost by selling'.i18n, p.realized),
            row(
              'Dividends'.i18n,
              'Since the first entry'.i18n,
              p.dividends,
            ),
          ]),
        ],
      ),
    ];
  }

  String _percent(double gain, double cost) => cost <= 0
      ? ''
      : '${gain > 0 ? '+' : ''}${(gain / cost * 100).toStringAsFixed(1)}%';
}

/// A share price with its decimals.
String _price(double value) =>
    ServiceConfig.privacyModeHiddenNotifier.value
    ? obscuredAmountText
    : value.toStringAsFixed(2);

/// In Taiwan rising prices are red and falling ones green. The sign says the
/// same without color.
Color resultColor(BuildContext context, double value) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  if (value == 0) return AstraColors.of(context).muted;
  return value > 0
      ? (dark ? const Color(0xFFFF9F8E) : const Color(0xFFA33A2B))
      : (dark ? const Color(0xFF8FCB9B) : const Color(0xFF2F6B35));
}

String sideName(TradeSide side) => switch (side) {
  TradeSide.buy => 'Buy'.i18n,
  TradeSide.sell => 'Sell'.i18n,
  TradeSide.owned => 'Already owned'.i18n,
};

class HoldingSheet extends StatefulWidget {
  const HoldingSheet(this.summary, this.holding, {super.key});

  final FinanceSummary summary;
  final Holding holding;

  @override
  State<HoldingSheet> createState() => _HoldingSheetState();
}

class _HoldingSheetState extends State<HoldingSheet> {
  late final _price = TextEditingController(
    text: widget.holding.stock.price?.toString() ?? '',
  );

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _save(double price) async {
    final stock = widget.holding.stock
      ..price = price
      ..pricedOn = widget.summary.today;
    final saved = await tryFinance(context, () => FinanceService.save([stock]));
    if (saved && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final holding = widget.holding;
    final price = double.tryParse(_price.text.trim());
    return FinanceSheet(
      title: holding.stock.label,
      children: [
        InfoRow('Market value'.i18n, shownMoney(holding.value), strong: true),
        InfoRow('Cost'.i18n, shownMoney(holding.cost)),
        InfoRow('Unrealized'.i18n, signedMoney(holding.gain)),
        InfoRow('Realized'.i18n, signedMoney(holding.realized)),
        const SizedBox(height: 12),
        SheetField(
          controller: _price,
          label: 'Price per share'.i18n,
          onChanged: (_) => setState(() {}),
        ),
        SheetButton(
          label: 'Save this price'.i18n,
          onTap: price == null || !price.isFinite || price <= 0
              ? null
              : () => _save(price),
        ),
      ],
    );
  }
}

class TradeSheet extends StatelessWidget {
  const TradeSheet(this.summary, this.trade, {super.key});

  final FinanceSummary summary;
  final Trade trade;

  Future<void> _delete(BuildContext context) async {
    final confirmed = await confirmDelete(
      context,
      'Delete this trade?'.i18n,
      'Shares, cost and savings are calculated again without it.'.i18n,
    );
    if (!confirmed || !context.mounted) return;
    var possible = false;
    final done = await tryFinance(context, () async {
      possible = await FinanceService.deleteTrade(summary, trade);
    });
    if (!done || !context.mounted) return;
    if (possible) return Navigator.pop(context, true);
    Navigator.pop(context, false);
    say(context, 'A later sale needs these shares. Delete that one first.'.i18n);
  }

  @override
  Widget build(BuildContext context) => FinanceSheet(
    title: '${sideName(trade.side)} ${trade.symbol}',
    children: [
      InfoRow('Date'.i18n, shownDay(context, trade.day)),
      InfoRow('Shares'.i18n, shownShares(trade.shares)),
      InfoRow('Price per share'.i18n, _price(trade.price)),
      InfoRow('Commission and tax'.i18n, shownMoney(trade.fees)),
      const SizedBox(height: 10),
      TextButton(
        onPressed: () => _delete(context),
        child: Text(
          'Delete'.i18n,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    ],
  );
}

class TradeForm extends StatefulWidget {
  const TradeForm(this.summary, {super.key});

  final FinanceSummary summary;

  @override
  State<TradeForm> createState() => _TradeFormState();
}

class _TradeFormState extends State<TradeForm> {
  late TradeSide _side = widget.summary.portfolio.trades.isEmpty
      ? TradeSide.owned
      : TradeSide.buy;
  late DateTime _day = widget.summary.today;
  final _symbol = TextEditingController();
  final _shares = TextEditingController();
  final _price = TextEditingController();
  final _fees = TextEditingController();
  String? _problem;
  bool _saving = false;

  @override
  void dispose() {
    for (final field in [_symbol, _shares, _price, _fees]) {
      field.dispose();
    }
    super.dispose();
  }

  double? _number(TextEditingController field) {
    final value = double.tryParse(field.text.trim().replaceAll(',', ''));
    return value == null || !value.isFinite || value < 0 ? null : value;
  }

  Future<void> _pickDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(1990),
      lastDate: widget.summary.today,
    );
    if (day != null && mounted) setState(() => _day = day);
  }

  Future<void> _save() async {
    if (_saving) return;
    final s = widget.summary;
    final symbol = _symbol.text.trim().toUpperCase();
    final shares = _number(_shares), price = _number(_price);
    final fees = _fees.text.trim().isEmpty ? 0.0 : _number(_fees);
    if (!RegExp(r'^[0-9A-Z.\-]{1,12}$').hasMatch(symbol) ||
        shares == null ||
        shares <= 0 ||
        price == null ||
        price <= 0 ||
        fees == null) {
      return setState(
        () => _problem = 'Enter the symbol, the shares and the price'.i18n,
      );
    }
    final trade = Trade(
      FinanceItem.newId(),
      symbol: symbol,
      side: _side,
      shares: shares,
      price: price,
      fees: fees,
      day: _day,
    );
    if (_side == TradeSide.buy &&
        s.isTracking &&
        !_day.isBefore(s.account!.since) &&
        -trade.cash > math.max(0, s.savings)) {
      return setState(
        () => _problem = 'General savings has only %s. Move money there first.'.i18n.fill([shownMoney(math.max(0, s.savings))]),
      );
    }
    setState(() => _saving = true);
    var possible = false;
    final done = await tryFinance(context, () async {
      possible = await FinanceService.addTrade(s, trade);
    });
    if (!mounted) return;
    if (done && possible) return Navigator.pop(context, true);
    setState(() {
      _saving = false;
      if (done) _problem = 'You do not hold that many shares'.i18n;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final known = widget.summary.portfolio.holdings;
    return FinanceSheet(
      title: 'Add a trade'.i18n,
      children: [
        SegmentedPill<TradeSide>(
          options: {for (final side in TradeSide.values) side: sideName(side)},
          selected: _side,
          onSelected: (side) => setState(() {
            _side = side;
            _problem = null;
          }),
        ),
        const SizedBox(height: 10),
        Text(
          switch (_side) {
            TradeSide.buy => 'Paid from general savings. Not an expense, and outside the budget.'.i18n,
            TradeSide.sell => 'The money returns to general savings and is not income.'.i18n,
            TradeSide.owned => 'For shares bought earlier. Your savings do not change.'.i18n,
          },
          style: TextStyle(color: colors.muted),
        ),
        const SizedBox(height: 14),
        if (known.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final holding in known.take(6))
                PillButton(
                  label: holding.stock.label,
                  selected: _symbol.text.trim() == holding.stock.id,
                  onTap: () => setState(() => _symbol.text = holding.stock.id),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        SheetField(
          controller: _symbol,
          label: 'Symbol'.i18n,
          hint: '0050',
          number: false,
          maxLength: 12,
          onChanged: (_) => setState(() {}),
        ),
        SheetField(controller: _shares, label: 'Shares'.i18n, hint: '1000'),
        SheetField(
          controller: _price,
          label: _side == TradeSide.owned
              ? 'Average price per share'.i18n
              : 'Price per share'.i18n,
          hint: '93.15',
        ),
        if (_side != TradeSide.owned)
          SheetField(
            controller: _fees,
            label: 'Commission and tax'.i18n,
            hint: '0',
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PillButton(
            label: shownDay(context, _day),
            onTap: _pickDay,
          ),
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _problem!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        SheetButton(label: 'Save'.i18n, onTap: _saving ? null : _save),
      ],
    );
  }
}
