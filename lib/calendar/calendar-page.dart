import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/floating-bar/floating-bar-body.dart';
import 'package:piggybank/components/page-actions.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/records/components/period-panel.dart';
import 'package:piggybank/records/components/records-day-list.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// A calendar month with what was spent each day, and the chosen day's records.
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, this.onAdd, this.loadLedger = Ledger.load});

  final void Function(DateTime? date)? onAdd;

  /// Replaced in tests.
  final Future<Ledger> Function(DateTime from, DateTime to) loadLedger;

  @override
  State<CalendarPage> createState() => CalendarPageState();
}

class CalendarPageState extends State<CalendarPage> {
  static final _logger = Logger.withContext('CalendarPage');

  late DateTime _day = DateUtils.dateOnly(DateTime.now());
  Ledger? _ledger;

  /// Money spent and earned per day of the month.
  Map<int, ({double spent, double earned})> _days = const {};
  List<Record> _dayRecords = const [];
  int _request = 0;

  /// The day new records are dated to.
  DateTime get selectedDay => _day;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final request = ++_request;
    final from = DateTime(_day.year, _day.month);
    final to = DateTime(_day.year, _day.month + 1, 0, 23, 59, 59);
    try {
      final ledger = await widget.loadLedger(from, to);
      if (!mounted || request != _request) return;
      final days = <int, ({double spent, double earned})>{};
      for (final (records, expense) in [
        (ledger.expenseRecords, true),
        (ledger.incomeRecords, false),
      ]) {
        for (final record in records) {
          final day = record.dateTime.day;
          final old = days[day] ?? (spent: 0.0, earned: 0.0);
          final value = ledger.valueOf(record);
          days[day] = expense
              ? (spent: old.spent - value, earned: old.earned)
              : (spent: old.spent, earned: old.earned + value);
        }
      }
      setState(() {
        _ledger = ledger;
        _days = days;
        _dayRecords = _recordsOf(_day);
      });
    } catch (e, st) {
      _logger.handle(e, st, 'Could not load the calendar');
    }
  }

  List<Record> _recordsOf(DateTime day) => [
    for (final record in _ledger?.records ?? const <Record>[])
      if (DateUtils.isSameDay(record.dateTime, day)) record,
  ];

  void _select(DateTime day) => setState(() {
    _day = day;
    _dayRecords = _recordsOf(day);
  });

  /// Shows [month], on today when it is the current one.
  void _showMonth(DateTime month) {
    final now = DateTime.now();
    setState(() {
      _day = DateUtils.isSameMonth(month, now)
          ? DateUtils.dateOnly(now)
          : DateTime(month.year, month.month);
      _ledger = null;
      _days = const {};
      _dayRecords = const [];
    });
    reload();
  }

  Future<void> _openPanel() async {
    final choice = await showPeriodPanel(
      context,
      selected: _day,
      allowRanges: false,
      allowYear: false,
    );
    if (mounted && choice is MonthChoice) _showMonth(choice.month);
  }

  @override
  Widget build(BuildContext context) {
    final locale = resolveDateFormatLocaleTag(
      Localizations.localeOf(context).toString(),
    );
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        automaticallyImplyLeading: false,
        title: PeriodTitle(
          label: DateFormat.yMMMM(locale).format(_day),
          onTap: _openPanel,
        ),
        actions: [
          const PrivacyButton(),
          SettingsButton(onClosed: reload),
          const SizedBox(width: 4),
        ],
      ),
      body: GestureDetector(
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity.abs() < 500) return;
          _showMonth(
            DateTime(_day.year, _day.month + (velocity > 0 ? -1 : 1)),
          );
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: AstraCard(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                child: ValueListenableBuilder<bool>(
                  valueListenable: ServiceConfig.privacyModeHiddenNotifier,
                  builder: (context, hidden, _) => _month(locale, hidden),
                ),
              ),
            ),
            if (_dayRecords.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      DateFormat.MMMEd(locale).format(_day),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text('No entries yet.'.i18n),
                    if (widget.onAdd != null) ...[
                      const SizedBox(height: 10),
                      PillButton(
                        label: 'Add a new record'.i18n,
                        leading: const Icon(Icons.add, size: 20),
                        onTap: () => widget.onAdd!(_day),
                      ),
                    ],
                  ],
                ),
              )
            else
              RecordsDayList(
                _dayRecords,
                isSliver: false,
                onListBackCallback: reload,
                walletCurrencyMap: _ledger?.currencies ?? const {},
                onDateTapped: widget.onAdd,
              ),
            const BottomBarSpacer(extra: 0),
          ],
        ),
      ),
    );
  }

  Widget _month(String locale, bool hidden) {
    final colors = AstraColors.of(context);
    final first = DateTime(_day.year, _day.month);
    final count = DateUtils.getDaysInMonth(_day.year, _day.month);
    final weekStart = getFirstDayOfWeekIndex();
    final lead = (first.weekday - weekStart + 7) % 7;
    final names = DateFormat(null, locale).dateSymbols.STANDALONENARROWWEEKDAYS;
    final rows = ((lead + count) / 7).ceil();
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Text(
                  names[(weekStart + i) % 7],
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.muted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var i = row * 7 - lead + 1; i <= row * 7 - lead + 7; i++)
                Expanded(
                  child: i < 1 || i > count
                      ? const SizedBox(height: 56)
                      : _cell(DateTime(_day.year, _day.month, i), hidden),
                ),
            ],
          ),
      ],
    );
  }

  Widget _cell(DateTime day, bool hidden) {
    final colors = AstraColors.of(context);
    final selected = day == _day;
    final today = DateUtils.isSameDay(day, DateTime.now());
    final total = _days[day.day];
    final spent = total?.spent ?? 0, earned = total?.earned ?? 0;
    final amount = total == null
        ? ''
        : hidden
        ? '••'
        : spent > 0
        ? compactAmount(context, spent)
        : '+${compactAmount(context, earned)}';
    return Semantics(
      button: true,
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected ? colors.accent : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: today && !selected
                ? BorderSide(color: colors.accent)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _select(day),
            child: SizedBox(
              height: 52,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  children: [
                    Text(
                      '${day.day}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: selected || today
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected ? colors.onAccent : colors.ink,
                      ),
                    ),
                    Text(
                      amount,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: selected ? colors.onAccent : colors.muted,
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
}
