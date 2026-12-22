import 'package:piggybank/models/category.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/sticker-catalog.dart';

/// Average monthly salary per year, oldest first. Months without a salary do
/// not lower it, so a new job or a running year stays comparable.
Map<int, double> salaryPerYear(Ledger ledger) {
  final totals = <int, double>{};
  final months = <int, Set<int>>{};
  for (final record in ledger.incomeRecords) {
    if (!isSalary(record.category)) continue;
    final day = record.dateTime;
    totals[day.year] = (totals[day.year] ?? 0) + ledger.valueOf(record);
    (months[day.year] ??= {}).add(day.month);
  }
  return {
    for (final year in totals.keys.toList()..sort())
      if (totals[year]! > 0) year: totals[year]! / months[year]!.length,
  };
}

/// Shows the salary picture, or is called that. Bonuses are not included.
bool isSalary(Category? category) {
  if (category == null) return false;
  final name = (category.name ?? '').toLowerCase();
  return StickerCatalog.shownBy(category) == 'salary' ||
      const ['薪', 'salary', 'wage'].any(name.contains);
}
