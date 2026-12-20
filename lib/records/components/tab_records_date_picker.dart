import 'package:flutter/material.dart';
import 'package:i18n_extension/i18n_extension.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/i18n.dart';

import '../../components/year-picker.dart' as yp;
import '../../helpers/datetime-utility-functions.dart';
import '../../helpers/date_picker_utils.dart';
import '../../helpers/records-utility-functions.dart';
import '../../settings/constants/homepage-time-interval.dart';
import '../../services/service-config.dart';
import '../controllers/tab_records_controller.dart';

class TabRecordsDatePicker extends StatefulWidget {
  final TabRecordsController controller;
  final VoidCallback onDateSelected;

  const TabRecordsDatePicker({
    Key? key,
    required this.controller,
    required this.onDateSelected,
  }) : super(key: key);

  @override
  State<TabRecordsDatePicker> createState() => _DatePickerState();
}

class _DatePickerState extends State<TabRecordsDatePicker> {
  TabRecordsController get controller => widget.controller;
  late final current = calculateMonthCycle(
    DateTime.now(),
    getHomepageRecordsMonthStartDay(),
  ).first;
  late final selected = controller.customIntervalFrom ?? current;
  late int year = selected.year.clamp(1950, lastYear);
  final lastYear = DateTime.now().year + 1;
  bool busy = false;

  Future<DateTime?> _chooseYear() => yp.showYearPicker(
    context: context,
    initialDate: DateTime(year),
    firstDate: DateTime(1950),
    lastDate: DateTime(lastYear),
  );

  void _month(DateTime month) {
    final day = getHomepageRecordsMonthStartDay();
    final dates = calculateMonthCycle(
      DateTime(month.year, month.month + 1, 0),
      day,
    );
    updateAndClose(
      context,
      dates.first,
      dates.last,
      day == 1
          ? getMonthStr(dates.first)
          : getDateRangeStr(dates.first, dates.last),
      month.month,
      period: HomepageTimeInterval.CurrentMonth,
    );
  }

  void _year(int y) {
    final dates = calculateInterval(
      HomepageTimeInterval.CurrentYear,
      DateTime(y),
    );
    updateAndClose(
      context,
      dates.first,
      dates.last,
      getYearStr(dates.first),
      null,
      period: HomepageTimeInterval.CurrentYear,
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: AbsorbPointer(
        absorbing: busy,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: year > 1950
                        ? () => setState(() => year--)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    tooltip: MaterialLocalizations.of(context)
                        .previousPageTooltip,
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await _chooseYear();
                      if (mounted && picked != null)
                        setState(() => year = picked.year);
                    },
                    label: Text(
                      DateFormat.y(locale).format(DateTime(year)),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    icon: const Icon(Icons.expand_more),
                    iconAlignment: IconAlignment.end,
                  ),
                  IconButton(
                    onPressed: year < lastYear
                        ? () => setState(() => year++)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                  ),
                ],
              ),
              for (int row = 0; row < 3; row++)
                Row(
                  children: [
                    for (int m = row * 4 + 1; m <= row * 4 + 4; m++)
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final active =
                                controller.activePeriod ==
                                    HomepageTimeInterval.CurrentMonth &&
                                year == selected.year &&
                                m == selected.month;
                            return Semantics(
                              selected: active,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  backgroundColor: active
                                      ? colors.primaryContainer
                                      : null,
                                  foregroundColor: active
                                      ? colors.onPrimaryContainer
                                      : colors.onSurface,
                                ),
                                onPressed: () => _month(DateTime(year, m)),
                                child: Text(
                                  DateFormat.MMM(locale)
                                      .format(DateTime(year, m)),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              const Divider(),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: Text('This month'.i18n),
                    onPressed: () => _month(current),
                  ),
                  ActionChip(
                    label: Text('Last month'.i18n),
                    onPressed: () =>
                        _month(DateTime(current.year, current.month - 1)),
                  ),
                  ActionChip(
                    label: Text('This year'.i18n),
                    onPressed: () => _year(DateTime.now().year),
                  ),
                ],
              ),
              ListTile(
                leading: const Icon(Icons.date_range),
                title: Text('Date Range'.i18n),
                onTap: () => _pickDateRange(context),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_month),
                title: Text('Select year'.i18n),
                onTap: () async {
                  final picked = await _chooseYear();
                  if (mounted && picked != null) _year(picked.year);
                },
              ),
              ListTile(
                leading: const Icon(Icons.all_inclusive),
                title: Text('All'.i18n),
                onTap: () => _pickAllTime(context),
              ),
              if (controller.customIntervalFrom != null)
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: Text('Reset to default dates'.i18n),
                  onTap: () => _resetToDefault(context),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateRange(BuildContext context) async {
    DateTime currentDate = DateTime.now();
    DateTime lastDate = DateTime(lastYear, 12, 31);
    DateTime firstDate = DateTime(1950);
    final from = controller.customIntervalFrom;
    final to = controller.customIntervalTo;
    final initialDateTimeRange =
        from != null &&
            to != null &&
            !from.isBefore(firstDate) &&
            !DateUtils.dateOnly(to).isAfter(lastDate) &&
            !to.isBefore(from)
        ? DateTimeRange(start: from, end: to)
        : DateTimeRange(
            start: currentDate.subtract(const Duration(days: 7)),
            end: currentDate,
          );

    // Get user's first day of week preference
    int firstDayOfWeek = getFirstDayOfWeekIndex();

    DateTimeRange? dateTimeRange = await showDateRangePicker(
      context: context,
      firstDate: firstDate,
      lastDate: lastDate,
      initialDateRange: initialDateTimeRange,
      locale: I18n.locale,
      builder: (BuildContext context, Widget? child) {
        return DatePickerUtils.buildDatePickerWithFirstDayOfWeek(
          context,
          child,
          firstDayOfWeek,
        );
      },
    );

    if (context.mounted && dateTimeRange != null) {
      DateTime from = DateTime(
        dateTimeRange.start.year,
        dateTimeRange.start.month,
        dateTimeRange.start.day,
      );
      DateTime to = DateTime(
        dateTimeRange.end.year,
        dateTimeRange.end.month,
        dateTimeRange.end.day,
        23,
        59,
        59,
        999,
      );
      String header = getDateRangeStr(from, to);

      updateAndClose(context, from, to, header, to.month);
    }
  }

  Future<void> _pickAllTime(BuildContext context) async {
    DateTime currentDate = DateTime.now();
    DateTime? firstRecordDate = await getDateTimeFirstRecord(
      ServiceConfig.database,
    );
    // Fall back to today if there are no records yet, so the range collapses
    // to "nothing to show" instead of a meaningless placeholder like 1970.
    DateTime from = firstRecordDate ?? currentDate;
    DateTime to = getEndOfMonth(currentDate.year, currentDate.month);
    String header = "All".i18n;

    if (!context.mounted) return;
    updateAndClose(context, from, to, header, null);
  }

  void updateAndClose(
    BuildContext context,
    DateTime from,
    DateTime to,
    String header,
    int? backgroundImageIndex, {
    HomepageTimeInterval period = HomepageTimeInterval.All,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    if (backgroundImageIndex != null) {
      controller.backgroundImageIndex = backgroundImageIndex;
    }
    try {
      await controller.updateCustomInterval(from, to, header, period: period);
      await controller.updateRecurrentRecordsAndFetchRecords();
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!context.mounted) return;
    widget.onDateSelected();
    Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _resetToDefault(BuildContext context) async {
    await controller.resetHomepageInterval();
    controller.backgroundImageIndex = DateTime.now().month;
    await controller.updateRecurrentRecordsAndFetchRecords();
    controller.onStateChanged();
    if (!context.mounted) return;
    widget.onDateSelected();
    Navigator.of(context, rootNavigator: true).pop();
  }
}
