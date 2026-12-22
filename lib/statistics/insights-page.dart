import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/components/floating-bar/floating-bar-body.dart';
import 'package:piggybank/components/page-actions.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/records/components/period-panel.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/records-export.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/statistics/category-tag-records-page.dart';
import 'package:piggybank/statistics/insight-period.dart';
import 'package:piggybank/statistics/insight-widgets.dart';
import 'package:piggybank/statistics/salary-growth.dart';
import 'package:piggybank/statistics/statistics-models.dart';
import 'package:piggybank/statistics/statistics-page.dart';
import 'package:piggybank/theme/astra-colors.dart';

enum _Kind { expenses, income, balance }

/// Where the money went: a chosen range, compared with the one before it.
class InsightsPage extends StatefulWidget {
  const InsightsPage({super.key, this.loadLedger = Ledger.load, this.now});

  /// Replaced in tests.
  final Future<Ledger> Function(DateTime from, DateTime to) loadLedger;
  final DateTime? now;

  @override
  State<InsightsPage> createState() => InsightsPageState();
}

class InsightsPageState extends State<InsightsPage> {
  static final _logger = Logger.withContext('InsightsPage');

  DateTime get _now => widget.now ?? DateTime.now();
  int get _startDay => getHomepageRecordsMonthStartDay();

  late InsightPeriod _period = InsightPeriod.month(_now, startDay: _startDay);
  _Kind _kind = _Kind.expenses;

  /// Everything needed by the page: chart, period and comparison.
  Ledger? _ledger;
  bool _failed = false;
  int _request = 0;

  Map<int, double> _salaries = const {};
  int? _salaryYear;
  FinanceSummary? _finance;

  int? _slice, _bar;
  bool _showAll = false;

  late Ledger _current, _previous;
  late DateTime _elapsedEnd;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final request = ++_request;
    final now = _now;
    final period = _period;
    final previous = period.previous(now);
    final firstBar = period.buckets.first;
    final from = previous.from.isBefore(firstBar) ? previous.from : firstBar;
    try {
      final ledger = await widget.loadLedger(from, period.to);
      // A later choice may have finished first.
      if (!mounted || request != _request) return;
      setState(() {
        _failed = false;
        _ledger = ledger;
        _elapsedEnd = period.elapsedEnd(now);
        _current = ledger.between(period.from, _elapsedEnd);
        _previous = ledger.between(previous.from, previous.to);
      });
      await _loadExtras();
    } catch (e, st) {
      _logger.handle(e, st, 'Could not load insights');
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  /// Read only for the view that shows them: both need the whole history.
  Future<void> _loadExtras() async {
    final request = _request;
    switch (_kind) {
      case _Kind.income:
        final all = await widget.loadLedger(DateTime(1970), _now);
        if (!mounted || request != _request) return;
        setState(() => _salaries = salaryPerYear(all));
      case _Kind.balance:
        final items = await FinanceService.items();
        final used = items.any((item) => item is SavingsAccount);
        final finance = used ? await FinanceService.load() : null;
        if (!mounted || request != _request) return;
        setState(() => _finance = finance);
      case _Kind.expenses:
    }
  }

  void _show(InsightPeriod period) {
    setState(() {
      _period = period;
      _ledger = null;
      _slice = _bar = null;
      _showAll = false;
    });
    reload();
  }

  Future<void> _selectRange(InsightRange range) async {
    // Stay around the period on screen, but never in the future.
    final anchor = _period.to.isAfter(_now) ? _now : _period.to;
    switch (range) {
      case InsightRange.month:
        _show(InsightPeriod.month(anchor, startDay: _startDay));
      case InsightRange.sixMonths:
        _show(InsightPeriod.sixMonths(anchor, startDay: _startDay));
      case InsightRange.year:
        _show(InsightPeriod.year(anchor.year));
      case InsightRange.custom:
        await _pickCustom();
    }
  }

  Future<void> _pickCustom() async {
    final range = await pickDateRange(
      context,
      initial: DateTimeRange(start: _period.from, end: _period.elapsedEnd(_now)),
    );
    if (mounted && range != null) {
      _show(InsightPeriod.custom(range.start, range.end));
    }
  }

  Future<void> _openPanel() async {
    if (_period.range == InsightRange.custom) return _pickCustom();
    final choice = await showPeriodPanel(
      context,
      selected: _period.range == InsightRange.sixMonths
          ? _period.buckets.last
          : _period.from,
      monthSelected: _period.range != InsightRange.year,
      allowRanges: false,
    );
    if (!mounted) return;
    switch (choice) {
      case MonthChoice(:final month):
        // The last day belongs to the cycle that starts in that month.
        final day = DateTime(month.year, month.month + 1, 0);
        _show(
          _period.range == InsightRange.sixMonths
              ? InsightPeriod.sixMonths(day, startDay: _startDay)
              : InsightPeriod.month(day, startDay: _startDay),
        );
      case YearChoice(:final year):
        _show(InsightPeriod.year(year));
      case _:
    }
  }

  Future<void> _openDetails() async {
    final wallets = await ServiceConfig.database.getAllWallets(
      profileId: ProfileService.instance.activeProfileId,
    );
    if (!mounted || _ledger == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StatisticsPage(
          _period.from,
          _period.to,
          _current.records,
          walletCurrencyMap: _current.currencies,
          walletMap: {
            for (final w in wallets)
              if (w.id != null) w.id!: w,
          },
          forecastHistory: _ledger!.records,
          showForecast: getShowStatisticsForecast(),
        ),
      ),
    );
  }

  Future<void> _openCategory(Category? category) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryTagRecordsPage(
          title: category?.name ?? '',
          category: category,
          records: [
            for (final r in _shownRecords)
              if (r.category == category) r,
          ],
          from: _period.from,
          to: _period.to,
          aggregationMethod: switch (_period.range) {
            InsightRange.month => AggregationMethod.DAY,
            InsightRange.custom when _period.unit == BucketUnit.day =>
              AggregationMethod.DAY,
            InsightRange.custom when _period.unit == BucketUnit.year =>
              AggregationMethod.YEAR,
            _ => AggregationMethod.MONTH,
          },
          walletCurrencyMap: _current.currencies,
        ),
      ),
    );
    if (mounted) reload();
  }

  Iterable<Record> get _shownRecords => _kind == _Kind.income
      ? _current.incomeRecords
      : _current.expenseRecords;

  double _valueOf(Ledger ledger) => switch (_kind) {
    _Kind.expenses => ledger.expenses,
    _Kind.income => ledger.income,
    _Kind.balance => ledger.balance,
  };

  String get _locale => resolveDateFormatLocaleTag(
    Localizations.localeOf(context).toString(),
  );

  String get _title {
    final p = _period;
    String month(DateTime day) => DateFormat.yMMM(_locale).format(day);
    return switch (p.range) {
      InsightRange.month when _startDay == 1 => DateFormat.yMMMM(
        _locale,
      ).format(p.from),
      InsightRange.sixMonths when _startDay == 1 =>
        '${month(p.from)} – ${month(p.to)}',
      InsightRange.year => DateFormat.y(_locale).format(p.from),
      _ => getDateRangeStr(p.from, p.to),
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: false,
      automaticallyImplyLeading: false,
      title: PeriodTitle(label: _title, onTap: _openPanel),
      actions: [
        const PrivacyButton(),
        if (_ledger != null)
          ExportMenuButton(
            onSelected: (format) => exportRecords(
              context,
              format,
              records: _current.records,
              from: _period.from,
              to: _period.to,
            ),
          ),
        SettingsButton(onClosed: reload),
        const SizedBox(width: 4),
      ],
    ),
    body: ValueListenableBuilder<bool>(
      valueListenable: ServiceConfig.privacyModeHiddenNotifier,
      builder: (context, hidden, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          SegmentedPill<InsightRange>(
            options: {
              InsightRange.month: 'Month'.i18n,
              InsightRange.sixMonths: '6 months'.i18n,
              InsightRange.year: 'Year'.i18n,
              InsightRange.custom: 'Custom'.i18n,
            },
            selected: _period.range,
            onSelected: _selectRange,
          ),
          const SizedBox(height: 18),
          if (_failed)
            Center(child: Text('Something went wrong'.i18n))
          else if (_ledger == null)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            _headline(hidden),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (kind, label) in [
                  (_Kind.expenses, 'Expenses'.i18n),
                  (_Kind.income, 'Income'.i18n),
                  (_Kind.balance, 'Net balance'.i18n),
                ])
                  PillButton(
                    label: label,
                    selected: kind == _kind,
                    onTap: () {
                      setState(() {
                        _kind = kind;
                        _slice = null;
                        _showAll = false;
                      });
                      _loadExtras();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _kind == _Kind.balance ? _flow(hidden) : _breakdown(hidden),
            const SizedBox(height: 14),
            _trend(hidden),
            if (_kind == _Kind.balance && (_finance?.isTracking ?? false))
              _destinations(_finance!),
            if (_kind == _Kind.income && _salaries.length > 1)
              _salaryGrowth(hidden),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _openDetails,
              child: Text('Statistics'.i18n),
            ),
          ],
          const BottomBarSpacer(extra: 0),
        ],
      ),
    ),
  );

  String _money(double value, bool hidden) =>
      hidden ? obscuredAmountText : formatDefaultCurrencyAmount(value);

  /// "Same time last month" and the like, for the running or finished period.
  String get _previousName => switch (_period.range) {
    InsightRange.month => 'last month'.i18n,
    InsightRange.sixMonths => 'the previous six months'.i18n,
    InsightRange.year => 'last year'.i18n,
    InsightRange.custom => 'the period before'.i18n,
  };

  Widget _headline(bool hidden) {
    final value = _valueOf(_current);
    final before = _valueOf(_previous);
    final comparable = _previous.records.isNotEmpty;
    final difference = value - before;
    final kindName = switch (_kind) {
      _Kind.expenses => 'Expenses'.i18n,
      _Kind.income => 'Income'.i18n,
      _Kind.balance => 'Net balance'.i18n,
    };
    final previous = _period.previous(_now);
    // While a period runs, name the days it is compared with.
    final running = _period.isRunning(_now) && comparable;
    final date = DateFormat.MMMd(_locale);
    final amount = _money(difference.abs(), hidden);
    final headline = !comparable
        ? '$kindName ${_money(value, hidden)}'
        : hidden || difference.abs() < .005
        ? '$kindName ${_money(value, hidden)}'
        : switch ((_kind, difference > 0)) {
            (_Kind.expenses, true) => 'Compared with %s: spent %s more'.i18n,
            (_Kind.expenses, false) => 'Compared with %s: spent %s less'.i18n,
            (_Kind.income, true) => 'Compared with %s: earned %s more'.i18n,
            (_Kind.income, false) => 'Compared with %s: earned %s less'.i18n,
            (_Kind.balance, true) => 'Compared with %s: saved %s more'.i18n,
            (_Kind.balance, false) => 'Compared with %s: saved %s less'.i18n,
          }.fill([_previousName, amount]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          headline,
          style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
        ),
        if (comparable)
          Text(
            [
              '$kindName ${_money(value, hidden)}',
              '$_previousName ${_money(before, hidden)}',
              if (running)
                '${date.format(previous.from)} – ${date.format(previous.to)}',
            ].join(' · '),
            style: TextStyle(color: AstraColors.of(context).muted),
          ),
      ],
    );
  }

  Widget _breakdown(bool hidden) {
    final colors = AstraColors.of(context);
    final expense = _kind == _Kind.expenses;
    final totals = categoryTotals(_current, _shownRecords, expense: expense);
    if (totals.isEmpty) {
      return AstraCard(
        child: SizedBox(
          height: 120,
          child: Center(child: Text('No entries yet.'.i18n)),
        ),
      );
    }
    final before = {
      for (final t in categoryTotals(
        _previous,
        expense ? _previous.expenseRecords : _previous.incomeRecords,
        expense: expense,
      ))
        t.category: t.total,
    };
    // Refunds can push a category below zero; it is listed but has no slice.
    final positive = totals.where((t) => t.total > 0).toList();
    final named = positive.take(AstraColors.lightChart.length).toList();
    final other = positive
        .skip(named.length)
        .fold(0.0, (sum, t) => sum + t.total);
    final sum = positive.fold(0.0, (sum, t) => sum + t.total);
    final values = [for (final t in named) t.total, if (other > 0) other];
    final slice = _slice != null && _slice! < values.length ? _slice : null;
    final selectedName = slice == null
        ? null
        : slice < named.length
        ? named[slice].category?.name ?? ''
        : 'Others'.i18n;
    String percent(double value) =>
        sum <= 0 ? '' : '${(value / sum * 100).round()}%';

    Widget row(int index, CategoryTotal item) {
      final change = item.total - (before[item.category] ?? 0);
      final note = _previous.records.isEmpty || hidden
          ? null
          : change.abs() < .005
          ? 'No change'.i18n
          : change > 0
          ? '%s more'.i18n.fill([_money(change, false)])
          : '%s less'.i18n.fill([_money(-change, false)]);
      return InkWell(
        onTap: () => _openCategory(item.category),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          child: Row(
            children: [
              Container(
                width: 9,
                height: 30,
                decoration: BoxDecoration(
                  color: item.total <= 0
                      ? colors.track
                      : index < named.length
                      ? colors.chart[index]
                      : colors.chartOther,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 10),
              CategoryIconCircle(
                categoryName: item.category?.name,
                iconEmoji: item.category?.iconEmoji,
                iconDataFromDefaultIconSet: item.category?.icon,
                backgroundColor: item.category?.color,
                circleSize: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.category?.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.total > 0)
                      Text(
                        percent(item.total),
                        style: TextStyle(fontSize: 13, color: colors.muted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _money(item.total, hidden),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (note != null)
                    Text(
                      note,
                      style: TextStyle(fontSize: 13, color: colors.muted),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    const collapsed = 7;
    final shown = _showAll ? totals : totals.take(collapsed).toList();
    return AstraCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: DonutChart(
              values: values,
              colors: [
                ...colors.chart.take(named.length),
                if (other > 0) colors.chartOther,
              ],
              selected: slice,
              onSelected: (index) => setState(() => _slice = index),
              child: Column(
                children: [
                  Text(
                    selectedName ??
                        (expense ? 'Expenses'.i18n : 'Income'.i18n),
                    style: TextStyle(fontSize: 13, color: colors.muted),
                  ),
                  Text(
                    _money(
                      slice == null ? _valueOf(_current) : values[slice],
                      hidden,
                    ),
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (slice != null)
                    Text(
                      percent(values[slice]),
                      style: TextStyle(fontSize: 13, color: colors.muted),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final (i, item) in shown.indexed) row(i, item),
          if (totals.length > collapsed)
            TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(_showAll ? 'Show less'.i18n : 'Show all'.i18n),
            ),
        ],
      ),
    );
  }

  /// What became of the balance.
  Widget _destinations(FinanceSummary finance) {
    final colors = AstraColors.of(context);
    final parts = finance.destinations(
      _period.from,
      _elapsedEnd,
      _current.balance,
    );
    return FinanceCard(
      children: [
        CardTitle('Where the balance went'.i18n),
        ShareBar([
          (colors.budgetColor, parts.budget),
          (colors.savingsColor, parts.savings),
          (colors.fundsColor, parts.funds),
          (colors.reserveColor, parts.reserve),
        ]),
        const SizedBox(height: 6),
        Rows([
          for (final (color, label, value) in [
            (colors.budgetColor, 'Budget not spent yet'.i18n, parts.budget),
            (colors.savingsColor, 'General savings'.i18n, parts.savings),
            (colors.fundsColor, 'Funds'.i18n, parts.funds),
            (colors.reserveColor, 'Emergency fund'.i18n, parts.reserve),
          ])
            if (value != 0)
              MoneyRow(color: color, title: label, amount: signedMoney(value)),
        ]),
      ],
    );
  }

  Widget _salaryGrowth(bool hidden) {
    final years = _salaries.keys.toList();
    final shown = years.length > 7 ? years.sublist(years.length - 7) : years;
    final index = shown.indexOf(_salaryYear ?? shown.last);
    final selected = index < 0 ? shown.length - 1 : index;
    final year = shown[selected];
    final value = _salaries[year]!;
    final before = _salaries[year - 1];
    final change = before == null ? null : (value - before) / before * 100;
    return FinanceCard(
      children: [
        CardTitle('Salary growth'.i18n),
        Text(
          [
            '%s: %s a month on average'.i18n.fill(['$year', shownMoney(value)]),
            if (change != null)
              (change >= 0
                      ? '%s more than the year before'.i18n
                      : '%s less than the year before'.i18n)
                  .fill(['${change.abs().toStringAsFixed(1)}%']),
            'Only months with a salary count.'.i18n,
          ].join('\n'),
          style: TextStyle(color: AstraColors.of(context).muted),
        ),
        const SizedBox(height: 12),
        TrendBars(
          values: [for (final year in shown) hidden ? 0 : _salaries[year]!],
          labels: [for (final year in shown) '$year'],
          valueLabels: [
            for (final year in shown)
              hidden ? '••' : compactAmount(context, _salaries[year]!),
          ],
          selected: selected,
          onSelected: (index) => setState(() => _salaryYear = shown[index]),
        ),
      ],
    );
  }

  /// Income against expenses, on one scale.
  Widget _flow(bool hidden) {
    final colors = AstraColors.of(context);
    final income = _current.income, expenses = _current.expenses;
    final largest = [income, expenses, .01].reduce((a, b) => a > b ? a : b);
    Widget row(String label, double value, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(
                _money(value, hidden),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: hidden ? 0 : (value / largest).clamp(0.0, 1.0),
              minHeight: 9,
              color: color,
              backgroundColor: colors.track,
            ),
          ),
        ],
      ),
    );
    return AstraCard(
      child: Column(
        children: [
          row('Income'.i18n, income, colors.accentMid),
          row('Expenses'.i18n, expenses, colors.accent),
        ],
      ),
    );
  }

  Widget _trend(bool hidden) {
    final colors = AstraColors.of(context);
    final starts = _period.buckets;
    final values = [
      for (final (i, start) in starts.indexed)
        _valueOf(
          _ledger!.between(
            start,
            (i + 1 < starts.length ? starts[i + 1] : _period.to
                    .add(const Duration(seconds: 1)))
                .subtract(const Duration(microseconds: 1)),
          ),
        ),
    ];
    final format = switch (_period.unit) {
      BucketUnit.day => DateFormat.d(_locale),
      BucketUnit.month => DateFormat.MMM(_locale),
      BucketUnit.year => DateFormat.y(_locale),
    };
    // Days show as bare numbers; "22日" would not fit.
    final labels = [
      for (final day in starts)
        _period.unit == BucketUnit.day
            ? '${day.day}'
            : _period.unit == BucketUnit.year
            ? '${day.year}'
            : format.format(day),
    ];
    var selected = _bar ?? starts.length - 1;
    // Point at today rather than at the end of a running year.
    if (_bar == null) {
      while (selected > 0 && starts[selected].isAfter(_now)) selected--;
    }
    final full = _period.unit == BucketUnit.day
        ? DateFormat.MMMd(_locale).format(starts[selected])
        : _period.unit == BucketUnit.month
        ? DateFormat.yMMM(_locale).format(starts[selected])
        : labels[selected];
    return AstraCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  switch (_period.unit) {
                    BucketUnit.day => 'Every day'.i18n,
                    BucketUnit.month => 'Every month'.i18n,
                    BucketUnit.year => 'Every year'.i18n,
                  },
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$full ${_money(values[selected], hidden)}',
                style: TextStyle(fontSize: 13.5, color: colors.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TrendBars(
            values: hidden ? List.filled(values.length, 0) : values,
            labels: labels,
            valueLabels: [
              for (final value in values)
                hidden ? '••' : compactAmount(context, value),
            ],
            selected: selected,
            onSelected: (index) => setState(() => _bar = index),
          ),
        ],
      ),
    );
  }
}
