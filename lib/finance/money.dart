/// Rounds to two decimals, so sums of amounts stay free of binary noise.
double toCents(double value) =>
    value.isFinite ? (value * 100).roundToDouble() / 100 + 0.0 : 0;

/// Calendar day as `yyyy-MM-dd`. Days have no time zone: a deposit made on the
/// 5th stays on the 5th wherever the phone travels.
String dayText(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

DateTime? parseDay(Object? text) {
  if (text is! String) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) return null;
  return DateTime(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
}

DateTime dayOf(DateTime moment) =>
    DateTime(moment.year, moment.month, moment.day);
