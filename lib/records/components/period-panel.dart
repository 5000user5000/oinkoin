import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/helpers/date_picker_utils.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// What the user chose in the period panel.
sealed class PeriodChoice {
  const PeriodChoice();
}

/// The month cycle named after [month].
class MonthChoice extends PeriodChoice {
  const MonthChoice(this.month);
  final DateTime month;
}

class YearChoice extends PeriodChoice {
  const YearChoice(this.year);
  final int year;
}

class CustomRangeChoice extends PeriodChoice {
  const CustomRangeChoice();
}

class AllTimeChoice extends PeriodChoice {
  const AllTimeChoice();
}

/// Opens the panel right below the app bar of [context]'s page, dimming the
/// rest. The app bar stays visible, so the title still reads as the anchor.
Future<PeriodChoice?> showPeriodPanel(
  BuildContext context, {
  required DateTime selected,
  bool monthSelected = true,
  bool allowRanges = true,
  bool allowYear = true,
}) {
  return showGeneralDialog<PeriodChoice>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, animation, _) {
      final top = MediaQuery.paddingOf(dialogContext).top + kToolbarHeight;
      return Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(dialogContext),
            child: SizedBox(height: top, width: double.infinity),
          ),
          Expanded(
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: () => Navigator.pop(dialogContext),
                      child: FadeTransition(
                        opacity: animation,
                        child: const ColoredBox(color: Color(0x73000000)),
                      ),
                    ),
                  ),
                  SlideTransition(
                    position: Tween(
                      begin: const Offset(0, -1),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                    child: PeriodPanel(
                      selected: selected,
                      monthSelected: monthSelected,
                      allowRanges: allowRanges,
                      allowYear: allowYear,
                      onChosen: (choice) =>
                          Navigator.pop(dialogContext, choice),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// All months of a year, with a decade view behind the year title so any
/// number of years stays one page of ten.
class PeriodPanel extends StatefulWidget {
  const PeriodPanel({
    super.key,
    required this.selected,
    required this.onChosen,
    this.monthSelected = true,
    this.allowRanges = true,
    this.allowYear = true,
    this.loadLedger = Ledger.load,
  });

  final DateTime selected;

  /// Whether [selected] is a single month; false while a longer range is on.
  final bool monthSelected;
  final bool allowRanges, allowYear;
  final ValueChanged<PeriodChoice> onChosen;

  /// Reads the records behind the amounts. Replaced in tests.
  final Future<Ledger> Function(DateTime from, DateTime to) loadLedger;

  static const firstYear = 1950;

  @override
  State<PeriodPanel> createState() => _PeriodPanelState();
}

class _PeriodPanelState extends State<PeriodPanel> {
  static final _lastYear = DateTime.now().year + 1;

  late int _year = widget.selected.year.clamp(PeriodPanel.firstYear, _lastYear);
  bool _pickingYear = false;

  /// Spent per month (key: year * 100 + month) or per year (key: year).
  final Map<int, double> _spent = {};
  final Set<int> _loadedYears = {};

  int get _decade => _year ~/ 10 * 10;

  @override
  void initState() {
    super.initState();
    _load(_year, _year);
  }

  /// Adds up the years not seen yet. Kept for the panel's lifetime only.
  Future<void> _load(int first, int last) async {
    final years = [
      for (var y = first; y <= math.min(last, DateTime.now().year); y++)
        if (!_loadedYears.contains(y)) y,
    ];
    if (years.isEmpty) return;
    _loadedYears.addAll(years);
    final startDay = getHomepageRecordsMonthStartDay();
    final from = calculateMonthCycle(
      DateTime(years.first, 2, 0),
      startDay,
    ).first;
    final to = calculateMonthCycle(DateTime(years.last, 13, 0), startDay).last;
    final Ledger ledger;
    try {
      ledger = await widget.loadLedger(from, to);
    } catch (_) {
      // The amounts are a hint; the months still work without them.
      return;
    }
    if (!mounted) return;
    final spent = <int, double>{};
    for (final record in ledger.expenseRecords) {
      // A cycle is named after the month it starts in.
      final start = calculateMonthCycle(record.dateTime, startDay).first;
      final value = -ledger.valueOf(record);
      if (!years.contains(start.year)) continue;
      for (final key in [start.year * 100 + start.month, start.year]) {
        spent[key] = (spent[key] ?? 0) + value;
      }
    }
    setState(() => _spent.addAll(spent));
  }

  void _show(int year) {
    setState(() => _year = year.clamp(PeriodPanel.firstYear, _lastYear));
    _pickingYear ? _load(_decade, _decade + 9) : _load(_year, _year);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final locale = resolveDateFormatLocaleTag(
      Localizations.localeOf(context).toString(),
    );
    final step = _pickingYear ? 10 : 1;
    final yearName = DateFormat.y(locale).format(DateTime(_year));
    return Material(
      color: colors.background,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: (_pickingYear ? _decade : _year) >
                            PeriodPanel.firstYear
                        ? () => _show(_year - step)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).previousPageTooltip,
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () {
                        _pickingYear = !_pickingYear;
                        _show(_year);
                      },
                      iconAlignment: IconAlignment.end,
                      icon: Icon(
                        _pickingYear ? Icons.expand_less : Icons.expand_more,
                      ),
                      style: TextButton.styleFrom(foregroundColor: colors.ink),
                      label: Text(
                        _pickingYear ? '$_decade – ${_decade + 9}' : yearName,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed:
                        (_pickingYear ? _decade + 9 : _year) < _lastYear
                        ? () => _show(_year + step)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              _pickingYear ? _years() : _months(locale),
              const SizedBox(height: 12),
              _shortcuts(yearName),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grid(List<Widget> cells) => GridView.count(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    crossAxisCount: 4,
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio: 1.45,
    children: cells,
  );

  Widget _months(String locale) => _grid([
    for (var month = 1; month <= 12; month++)
      _cell(
        DateFormat.MMM(locale).format(DateTime(_year, month)),
        amount: _spent[_year * 100 + month],
        selected:
            widget.monthSelected &&
            _year == widget.selected.year &&
            month == widget.selected.month,
        onTap: () => widget.onChosen(MonthChoice(DateTime(_year, month))),
      ),
  ]);

  Widget _years() => _grid([
    for (var year = _decade; year < _decade + 10; year++)
      _cell(
        '$year',
        amount: _spent[year],
        selected: year == widget.selected.year,
        onTap: year < PeriodPanel.firstYear || year > _lastYear
            ? null
            : () {
                _pickingYear = false;
                _show(year);
              },
      ),
  ]);

  Widget _cell(
    String label, {
    required double? amount,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    final colors = AstraColors.of(context);
    final ink = selected ? colors.onAccent : colors.ink;
    return Semantics(
      selected: selected,
      button: true,
      child: Opacity(
        opacity: onTap == null ? .35 : 1,
        child: Material(
          color: selected ? colors.accent : colors.card,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15.5,
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (amount != null && amount > 0)
                      Text(
                        ServiceConfig.privacyModeHiddenNotifier.value
                            ? '•••'
                            : compactAmount(context, amount),
                        style: TextStyle(
                          fontSize: 12,
                          color: selected ? ink : colors.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _shortcuts(String yearName) {
    final now = calculateMonthCycle(
      DateTime.now(),
      getHomepageRecordsMonthStartDay(),
    ).first;
    Widget button(String label, PeriodChoice choice) => Expanded(
      child: OutlinedButton(
        onPressed: () => widget.onChosen(choice),
        child: FittedBox(child: Text(label)),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            button('This month'.i18n, MonthChoice(now)),
            if (!_pickingYear && widget.allowYear) ...[
              const SizedBox(width: 8),
              button('All of %s'.i18n.fill([yearName]), YearChoice(_year)),
            ],
          ],
        ),
        if (widget.allowRanges) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              button('Date Range'.i18n, const CustomRangeChoice()),
              const SizedBox(width: 8),
              button('All records'.i18n, const AllTimeChoice()),
            ],
          ),
        ],
      ],
    );
  }
}

/// Asks for a custom range with the system date range picker.
Future<DateTimeRange?> pickDateRange(
  BuildContext context, {
  DateTimeRange? initial,
}) {
  final now = DateTime.now();
  final first = DateTime(PeriodPanel.firstYear);
  final last = DateTime(now.year + 1, 12, 31);
  final valid =
      initial != null &&
      !initial.start.isBefore(first) &&
      !DateUtils.dateOnly(initial.end).isAfter(last);
  final firstDayOfWeek = getFirstDayOfWeekIndex();
  return showDateRangePicker(
    context: context,
    firstDate: first,
    lastDate: last,
    initialDateRange: valid
        ? initial
        : DateTimeRange(
            start: DateTime(now.year, now.month, now.day - 6),
            end: now,
          ),
    builder: (context, child) =>
        DatePickerUtils.buildDatePickerWithFirstDayOfWeek(
          context,
          child,
          firstDayOfWeek,
        ),
  );
}

/// Short amount for tight cells, e.g. "2.6萬" or "26K".
String compactAmount(BuildContext context, double amount) {
  final tag = findNumberFormatLocaleTag(
    Localizations.localeOf(context).toString(),
  );
  if (amount.abs() < 10000) {
    return NumberFormat.decimalPattern(
      tag ?? kIntlFallbackLocale,
    ).format(amount.round());
  }
  return NumberFormat.compact(locale: tag ?? kIntlFallbackLocale).format(amount);
}

/// App bar title that opens the period panel.
class PeriodTitle extends StatelessWidget {
  const PeriodTitle({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'date-text',
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const Icon(Icons.expand_more, size: 22),
          ],
        ),
      ),
    ),
  );
}
