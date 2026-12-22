import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';

/// Records of a date range with the currencies needed to add them up.
class Ledger {
  Ledger(Iterable<Record?> records, this.currencies)
    : records = [
        for (final record in records)
          if (record != null && isCountedInStatistics(record)) record,
      ];

  /// Expenses and income; transfers between own wallets are left out.
  final List<Record> records;
  final Map<int, String?> currencies;

  /// Loads the active profile's saved records from [from] to [to].
  static Future<Ledger> load(DateTime from, DateTime to) async {
    final database = ServiceConfig.database;
    final profileId = ProfileService.instance.activeProfileId;
    final (records, wallets) = await (
      getRecordsByInterval(database, from, to, profileId: profileId),
      database.getAllWallets(profileId: profileId),
    ).wait;
    return Ledger(records, buildWalletCurrencyMap(wallets));
  }

  Iterable<Record> get expenseRecords =>
      records.where(isExpenseRecordForStatistics);
  Iterable<Record> get incomeRecords =>
      records.where(isIncomeRecordForStatistics);

  /// Signed value in the main currency.
  double valueOf(Record record) =>
      convertRecordValueToDefaultCurrency(record, currencies);

  /// Money spent, as a positive number. A refund entered as a positive
  /// expense lowers it.
  late final double expenses = -expenseRecords.fold<double>(
    0,
    (sum, r) => sum + valueOf(r),
  );
  late final double income = incomeRecords.fold<double>(
    0,
    (sum, r) => sum + valueOf(r),
  );
  double get balance => income - expenses;

  /// The part of this ledger between two local dates, both included.
  Ledger between(DateTime from, DateTime to) => Ledger(
    records.where((r) => !r.dateTime.isBefore(from) && !r.dateTime.isAfter(to)),
    currencies,
  );
}

/// Total of one category, positive for the kind being looked at.
typedef CategoryTotal = ({Category? category, double total});

/// Totals of [records] per category, largest first.
List<CategoryTotal> categoryTotals(
  Ledger ledger,
  Iterable<Record> records, {
  required bool expense,
}) {
  final totals = <Category?, double>{};
  for (final record in records) {
    final value = ledger.valueOf(record);
    totals.update(
      record.category,
      (sum) => sum + (expense ? -value : value),
      ifAbsent: () => expense ? -value : value,
    );
  }
  return [
    for (final MapEntry(:key, :value) in totals.entries)
      if (value != 0) (category: key, total: value),
  ]..sort((a, b) => b.total.compareTo(a.total));
}
