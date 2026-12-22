import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';

/// A record the user keeps entering: same category, note and amount.
typedef FrequentRecord = ({Category category, String title, double amount});

/// The most repeated entries of [records], most frequent first. Entries seen
/// once, transfers and generated recurring records are left out.
List<FrequentRecord> frequentRecords(Iterable<Record> records) {
  final counts = <FrequentRecord, int>{};
  for (final record in records) {
    final category = record.category;
    final value = record.value;
    if (category == null ||
        category.isArchived ||
        value == null ||
        value == 0 ||
        record.isTransfer ||
        record.recurrencePatternId != null) {
      continue;
    }
    counts.update(
      (
        category: category,
        title: record.title?.trim() ?? '',
        amount: value.abs(),
      ),
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }
  final repeated = counts.entries.where((entry) => entry.value > 1).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return [for (final entry in repeated) entry.key];
}
