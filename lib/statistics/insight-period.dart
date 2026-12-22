import 'package:piggybank/helpers/datetime-utility-functions.dart';

enum InsightRange { month, sixMonths, year, custom }

enum BucketUnit { day, month, year }

/// A range of the insights page and the earlier range it is compared with.
class InsightPeriod {
  InsightPeriod._(
    this.range,
    this.from,
    this.to,
    this._months, [
    this._startDay = 1,
  ]);

  final InsightRange range;

  /// Local bounds, both included.
  final DateTime from, to;

  /// Length in month cycles; null for custom ranges, which use days.
  final int? _months;

  /// Day of the month on which cycles start; [from] may be clamped below it.
  final int _startDay;

  /// The month cycle that contains [day]; cycles start on [startDay].
  factory InsightPeriod.month(DateTime day, {int startDay = 1}) {
    final cycle = calculateMonthCycle(day, startDay);
    return InsightPeriod._(InsightRange.month, cycle[0], cycle[1], 1, startDay);
  }

  /// Six month cycles, the last one containing [day].
  factory InsightPeriod.sixMonths(DateTime day, {int startDay = 1}) {
    final last = calculateMonthCycle(day, startDay);
    return InsightPeriod._(
      InsightRange.sixMonths,
      _addMonths(last[0], -5, startDay),
      last[1],
      6,
      startDay,
    );
  }

  factory InsightPeriod.year(int year) => InsightPeriod._(
    InsightRange.year,
    DateTime(year),
    DateTime(year + 1).subtract(const Duration(seconds: 1)),
    12,
  );

  factory InsightPeriod.custom(DateTime from, DateTime to) => InsightPeriod._(
    InsightRange.custom,
    DateTime(from.year, from.month, from.day),
    DateTime(to.year, to.month, to.day, 23, 59, 59),
    null,
  );

  static DateTime _addMonths(DateTime date, int months, int preferredDay) {
    final last = lastDayOf(date.year, date.month + months);
    return DateTime(
      date.year,
      date.month + months,
      preferredDay > last ? last : preferredDay,
      date.hour,
      date.minute,
      date.second,
    );
  }

  bool isRunning(DateTime now) => !now.isBefore(from) && !now.isAfter(to);

  /// The part that has happened by [now]: a running period stops at the end of
  /// today, so planned records do not count as spent.
  DateTime elapsedEnd(DateTime now) {
    if (!isRunning(now)) return to;
    final today = DateTime(now.year, now.month, now.day, 23, 59, 59);
    return today.isBefore(to) ? today : to;
  }

  /// The earlier range to compare with. While the period is running it covers
  /// the same number of days, so half a month is never compared with a full
  /// one.
  ({DateTime from, DateTime to}) previous(DateTime now) {
    final months = _months;
    if (months == null) {
      final days = DateTime.utc(to.year, to.month, to.day)
              .difference(DateTime.utc(from.year, from.month, from.day))
              .inDays +
          1;
      return (
        from: DateTime(from.year, from.month, from.day - days),
        to: DateTime(from.year, from.month, from.day - 1, 23, 59, 59),
      );
    }
    final start = _addMonths(from, -months, _startDay);
    final end = from.subtract(const Duration(seconds: 1));
    if (!isRunning(now)) return (from: start, to: end);
    final sameDay = _addMonths(elapsedEnd(now), -months, now.day);
    return (from: start, to: sameDay.isBefore(end) ? sameDay : end);
  }

  /// First days of the bars of the trend chart. A single month is shown among
  /// the five before it, short ranges per day, very long ones per year.
  List<DateTime> get buckets => switch (unit) {
    BucketUnit.day => [
      for (
        var day = from;
        !day.isAfter(to);
        day = DateTime(day.year, day.month, day.day + 1)
      )
        day,
    ],
    BucketUnit.month when range == InsightRange.custom => [
      for (
        var day = from;
        !day.isAfter(to);
        day = DateTime(day.year, day.month + 1)
      )
        day,
    ],
    BucketUnit.month => [
      for (
        var i = range == InsightRange.month ? -5 : 0, count = _months ?? 0;
        i < count;
        i++
      )
        _addMonths(from, i, _startDay),
    ],
    BucketUnit.year => [
      for (var day = from; !day.isAfter(to); day = DateTime(day.year + 1)) day,
    ],
  };

  BucketUnit get unit {
    if (range != InsightRange.custom) return BucketUnit.month;
    final days = to.difference(from).inDays;
    return days <= 45
        ? BucketUnit.day
        : days <= 366 * 2
        ? BucketUnit.month
        : BucketUnit.year;
  }
}
