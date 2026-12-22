import 'package:flutter/material.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/finance/fund-sheets.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// Divides the monthly income: the budget is set while seeing what the funds
/// and the emergency fund need.
class PlanPage extends StatefulWidget {
  const PlanPage({super.key, this.load = FinanceService.load});

  /// Replaced in tests.
  final Future<FinanceSummary> Function() load;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

typedef _Range = ({double max, double step});

class _PlanPageState extends State<PlanPage> {
  static final _logger = Logger.withContext('PlanPage');

  FinanceSummary? _summary;
  bool _failed = false;
  bool _saving = false;

  final _income = TextEditingController();
  double _budget = 0;
  _Range _budgetRange = (max: 60000, step: 1000);
  final Map<String, double> _monthly = {};
  final Map<String, _Range> _ranges = {};

  double get _incomeValue => typedAmount(_income) ?? 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _income.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await widget.load();
      if (!mounted) return;
      setState(() {
        final first = _summary == null;
        _summary = s;
        if (first) {
          _income.text = amountText(s.monthlyIncome);
          _budget = s.budgetTarget;
          _budgetRange = budgetSliderRange(
            current: s.budgetTarget,
            usual: s.usual?.perMonth,
          );
        }
        for (final fund in _funds(s)) {
          _monthly.putIfAbsent(fund.id, () => fund.monthly);
          _ranges[fund.id] = budgetSliderRange(
            current: fund.monthly,
            usual: s.monthlyIncome > 0 ? s.monthlyIncome / 8 : 5000,
          );
        }
      });
    } catch (e, st) {
      _logger.handle(e, st, 'Could not load the plan');
      if (mounted) setState(() => _failed = true);
    }
  }

  List<Fund> _funds(FinanceSummary s) => [
    for (final status in s.funds) status.fund,
    s.reserve?.fund ?? Fund.reserve(s.today),
  ];

  double _of(String id) => _monthly[id] ?? 0;

  double _rest(FinanceSummary s) => toCents(
    _incomeValue - _budget - _monthly.values.fold(0.0, (a, b) => a + b),
  );

  Future<void> _addFund() async {
    final fund = await showFinanceSheet<Fund>(context, FundForm(_summary!));
    if (fund != null && mounted) await _load();
  }

  Future<void> _save() async {
    final s = _summary!;
    if (_incomeValue <= 0) {
      return say(context, 'Enter your monthly income first'.i18n);
    }
    if (s.budgetTarget > 0 && _budget <= 0) {
      return say(context, 'Set a monthly budget'.i18n);
    }
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await tryFinance(
      context,
      () => FinanceService.savePlan(
        s,
        income: _incomeValue,
        budget: ServiceConfig.budgetsEnabled ? _budget : 0,
        monthly: {
          for (final fund in _funds(s))
            // The emergency fund appears once it is used.
            if (!fund.isReserve || s.reserve != null || _of(fund.id) > 0)
              fund: _of(fund.id),
        },
      ),
    );
    if (!mounted) return;
    saved ? Navigator.pop(context, true) : setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final rest = s == null ? 0.0 : _rest(s);
    final colors = AstraColors.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('Monthly plan'.i18n)),
      body: s == null
          ? Center(
              child: _failed
                  ? Text('Something went wrong'.i18n)
                  : const CircularProgressIndicator(),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: _content(s, colors, rest),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Column(
                    children: [
                      Text(
                        rest < 0
                            ? '%s more than the income'.i18n.fill([
                                formatDefaultCurrencyAmount(-rest),
                              ])
                            : '%s a month goes to savings'.i18n.fill([
                                formatDefaultCurrencyAmount(rest),
                              ]),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: rest < 0
                              ? Theme.of(context).colorScheme.error
                              : colors.ink,
                        ),
                      ),
                      if (rest < 0)
                        Text(
                          'General savings has to cover the difference.'.i18n,
                          style: TextStyle(fontSize: 13, color: colors.muted),
                        ),
                    ],
                  ),
                ),
                BottomActions(
                  children: [
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text('Save'.i18n),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  List<Widget> _content(FinanceSummary s, AstraColors colors, double rest) {
    final usual = s.usual;
    final reserve = s.reserve?.fund ?? Fund.reserve(s.today);
    final funds = s.funds.fold(0.0, (sum, f) => sum + _of(f.fund.id));
    final difference = usual == null ? 0.0 : toCents(_budget - usual.perMonth);
    final days = DateUtils.getDaysInMonth(s.today.year, s.today.month);
    return [
      SheetField(
        controller: _income,
        label: 'Monthly income'.i18n,
        onChanged: (_) => setState(() {}),
      ),
      ShareBar([
        (colors.budgetColor, _budget),
        (colors.savingsColor, rest),
        (colors.fundsColor, funds),
        (colors.reserveColor, _of(reserve.id)),
      ]),
      const SizedBox(height: 8),
      Wrap(
        spacing: 14,
        runSpacing: 6,
        children: [
          for (final (color, label, amount) in [
            (colors.budgetColor, 'Budget'.i18n, _budget),
            (colors.savingsColor, 'Savings'.i18n, rest < 0 ? 0.0 : rest),
            (colors.fundsColor, 'Funds'.i18n, funds),
            (colors.reserveColor, 'Emergency fund'.i18n, _of(reserve.id)),
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(radius: 5, backgroundColor: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$label ${formatDefaultCurrencyAmount(amount)}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
        ],
      ),
      if (ServiceConfig.budgetsEnabled)
        FinanceCard(
          children: [
            AmountSlider(
              label: 'Monthly budget'.i18n,
              color: colors.budgetColor,
              value: _budget,
              max: _budgetRange.max,
              step: _budgetRange.step,
              onChanged: (value) => setState(() => _budget = value),
              hint: [
                if (_budget > 0)
                  'About %s a day'.i18n.fill([
                    formatDefaultCurrencyAmount(_budget / days),
                  ]),
                if (usual != null && _budget > 0 && difference.abs() >= 1)
                  difference > 0
                      ? '%s more than usual'.i18n.fill([
                          formatDefaultCurrencyAmount(difference),
                        ])
                      : '%s less than usual'.i18n.fill([
                          formatDefaultCurrencyAmount(-difference),
                        ]),
              ].join(' · '),
            ),
          ],
        ),
      if (usual != null)
        FinanceCard(
          children: [
            CardTitle(
              'You usually spend %s a month'.i18n.fill([
                formatDefaultCurrencyAmount(usual.perMonth),
              ]),
            ),
            for (final item in usual.categories.take(6))
              InfoRow(item.category?.name ?? '', formatDefaultCurrencyAmount(item.total)),
            Text(
              'Average of the last %s months. What funds pay is not included.'.i18n.fill(['${usual.months}']),
              style: TextStyle(fontSize: 13, color: colors.muted),
            ),
            const SizedBox(height: 4),
          ],
        ),
      FinanceCard(
        children: [
          CardTitle(
            'Funds'.i18n,
            action: 'New fund'.i18n,
            onTap: _addFund,
          ),
          if (s.funds.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'For things that do not happen every month, such as travel. What you save up does not strain the budget later.'.i18n,
                style: TextStyle(color: colors.muted),
              ),
            ),
          for (final status in s.funds)
            _slider(status.fund, colors.fundsColor, _fundHint(s, status)),
        ],
      ),
      FinanceCard(
        children: [
          _slider(reserve, colors.reserveColor, _reserveHint(s, reserve)),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
        child: Text(
          'The budget counts at once. Funds get their share when the next salary is entered.'.i18n,
          style: TextStyle(fontSize: 13, color: colors.muted),
        ),
      ),
    ];
  }

  Widget _slider(Fund fund, Color color, String? hint) => AmountSlider(
    label: fundName(fund),
    color: color,
    value: _of(fund.id),
    max: _ranges[fund.id]!.max,
    step: _ranges[fund.id]!.step,
    onChanged: (value) => setState(() => _monthly[fund.id] = value),
    hint: hint,
  );

  int? _months(double missing, String fund) =>
      FinanceSummary.monthsToSave(missing, _of(fund));

  String? _fundHint(FinanceSummary s, FundStatus status) {
    final fund = status.fund;
    if (fund.resets) return 'Returns to savings'.i18n;
    final wish = s.wishes.where((w) => w.payer?.id == fund.id).firstOrNull;
    if (wish != null) {
      return switch (_months(wish.missing, fund.id)) {
        null => null,
        0 => '${wish.wish.name}: ${'You can buy it now'.i18n}',
        final months =>
          '${wish.wish.name}: ${'Affordable in %s'.i18n.fill([shownMonth(context, months)])}',
      };
    }
    final target = fund.target;
    if (target == null) return null;
    return switch (_months(target - status.balance, fund.id)) {
      null => null,
      0 => 'Reached'.i18n,
      final months => 'Full in %s'.i18n.fill([shownMonth(context, months)]),
    };
  }

  String? _reserveHint(FinanceSummary s, Fund reserve) {
    final target = s.reserveTarget;
    if (target == null) return null;
    final goal = '%s months'.i18n.fill(['${reserve.targetMonths}']);
    return switch (_months(target - s.reserveBalance, reserve.id)) {
      null => null,
      0 => '$goal: ${'Reached'.i18n}',
      final months =>
        '$goal: ${'Full in %s'.i18n.fill([shownMonth(context, months)])}',
    };
  }
}
