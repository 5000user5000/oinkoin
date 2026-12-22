import 'package:flutter/material.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// The highlighted card of the home page: what is left to spend this month.
class MonthlyBudgetCard extends StatelessWidget {
  const MonthlyBudgetCard({super.key, required this.status, this.onEdit});

  final MonthlyBudget status;

  /// Opens the budget editor. Null hides everything about budgets.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final hasBudget = status.budget != null;
    return Material(
      color: colors.hero,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
          child: ValueListenableBuilder<bool>(
            valueListenable: ServiceConfig.privacyModeHiddenNotifier,
            builder: (context, hidden, _) {
              String money(double value) =>
                  hidden ? obscuredAmountText : formatDefaultCurrencyAmount(value);
              final over = hasBudget && status.left < 0;
              return DefaultTextStyle.merge(
                style: TextStyle(fontSize: 14.5, color: colors.onHero),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !hasBudget
                          ? 'Spent this month'.i18n
                          : over
                          ? 'Over budget this month'.i18n
                          : 'Left to spend this month'.i18n,
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        money(hasBudget ? status.left.abs() : status.spent),
                        style: const TextStyle(
                          fontSize: 44,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (hasBudget && !over)
                      Text(
                        '%s days left, about %s a day'.i18n.fill([
                          '${status.daysLeft}',
                          money(status.perDay),
                        ]),
                      ),
                    if (status.paidElsewhere > 0)
                      Text(
                        '%s more came from funds or savings, outside the budget'.i18n.fill([
                          money(status.paidElsewhere),
                        ]),
                      ),
                    if (hasBudget) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: hidden ? 0 : status.usedShare.clamp(0.0, 1.0),
                          minHeight: 9,
                          color: colors.heroFill,
                          backgroundColor: colors.heroSoft,
                        ),
                      ),
                    ],
                    if (onEdit != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 12,
                              children: [
                                if (hasBudget)
                                  Text(
                                    'Spent %s (%s)'.i18n.fill([
                                      money(status.spent),
                                      hidden
                                          ? '••'
                                          : '${(status.usedShare * 100).round()}%',
                                    ]),
                                  ),
                                Text(
                                  hasBudget
                                      ? 'Budget %s'.i18n.fill([
                                          money(status.target),
                                        ])
                                      : 'Set a monthly budget'.i18n,
                                  style: TextStyle(
                                    fontWeight: hasBudget
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: colors.onHero,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Lets the user drag, step or type the monthly budget. Returns true when it
/// was saved.
Future<bool> showMonthlyBudgetSheet(
  BuildContext context,
  MonthlyBudget status,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => MonthlyBudgetSheet(status: status),
  );
  return saved ?? false;
}

class MonthlyBudgetSheet extends StatefulWidget {
  const MonthlyBudgetSheet({
    super.key,
    required this.status,
    this.loadUsual = MonthlyBudget.usualSpending,
  });

  final MonthlyBudget status;
  final Future<double?> Function() loadUsual;

  @override
  State<MonthlyBudgetSheet> createState() => _MonthlyBudgetSheetState();
}

class _MonthlyBudgetSheetState extends State<MonthlyBudgetSheet> {
  static final _logger = Logger.withContext('MonthlyBudgetSheet');

  late double _amount = widget.status.target;
  late var _range = budgetSliderRange(current: _amount);
  late final _text = TextEditingController(text: _format(_amount));
  double? _usual;
  bool _saving = false;

  String _format(double value) =>
      value <= 0 ? '' : getCurrencyValueString(value);

  @override
  void initState() {
    super.initState();
    _loadUsual();
  }

  Future<void> _loadUsual() async {
    final double? usual;
    try {
      usual = await widget.loadUsual();
    } catch (_) {
      return; // Only a hint.
    }
    if (!mounted || usual == null || usual <= 0) return;
    setState(() {
      _usual = usual;
      _range = budgetSliderRange(current: widget.status.target, usual: usual);
      // Start a new budget at what the user already spends.
      if (_amount <= 0 && _text.text.isEmpty) {
        _set((usual! / _range.step).round() * _range.step);
      }
    });
  }

  void _set(double value) {
    _amount = value < 0 ? 0 : value;
    _text.text = _format(_amount);
  }

  /// Moves to the next round step in [direction].
  void _stepBy(int direction) => setState(() {
    final steps = _amount / _range.step;
    final next = direction > 0 ? steps.floor() + 1 : steps.ceil() - 1;
    _set(next * _range.step);
  });

  Future<void> _save() async {
    if (_saving || _amount <= 0) return;
    setState(() => _saving = true);
    try {
      await widget.status.save(_amount);
      if (mounted) Navigator.pop(context, true);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not save the monthly budget');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Something went wrong'.i18n)),
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _round(IconData icon, String tooltip, VoidCallback? onTap) =>
      IconButton.filledTonal(
        onPressed: onTap,
        icon: Icon(icon),
        tooltip: tooltip,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          backgroundColor: AstraColors.of(context).track,
          foregroundColor: AstraColors.of(context).ink,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final usual = _usual;
    final days = DateUtils.getDaysInMonth(
      widget.status.cycle.start.year,
      widget.status.cycle.start.month,
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Monthly budget'.i18n,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _round(
                Icons.remove,
                'Less'.i18n,
                _amount <= 0 ? null : () => _stepBy(-1),
              ),
              Expanded(
                child: TextField(
                  controller: _text,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '0',
                    semanticCounterText: 'Monthly budget'.i18n,
                  ),
                  onChanged: (value) => setState(
                    () => _amount = (tryParseCurrencyString(value) ?? 0).abs(),
                  ),
                ),
              ),
              _round(Icons.add, 'More'.i18n, () => _stepBy(1)),
            ],
          ),
          Slider(
            value: _amount.clamp(0, _range.max),
            max: _range.max,
            divisions: (_range.max / _range.step).round(),
            onChanged: (value) => setState(() => _set(value)),
          ),
          if (_amount > 0)
            Text(
              'About %s a day'.i18n.fill([
                formatDefaultCurrencyAmount(_amount / days),
              ]),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.muted),
            ),
          if (usual != null)
            Text(
              'You usually spend %s a month'.i18n.fill([
                formatDefaultCurrencyAmount(usual),
              ]),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.muted),
            ),
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _amount > 0 && !_saving ? _save : null,
              child: Text('Save'.i18n),
            ),
          ),
        ],
      ),
    );
  }
}
