import 'dart:convert';

import 'package:piggybank/finance/money.dart';
import 'package:piggybank/models/budget.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:uuid/uuid.dart';

/// Where an expense is paid from, or where an income goes, as stored in
/// `records.allocation`. Null means "decide automatically": the fund that pays
/// for the category, otherwise the monthly budget.
abstract final class Allocation {
  static const budget = 'budget';
  static const savings = 'savings';
  static const _fund = 'fund:';
  static const _stock = 'stock:';

  static String fund(String id) => '$_fund$id';
  static String stock(String id) => '$_stock$id';

  static String? fundOf(String? value) => _after(value, _fund);
  static String? stockOf(String? value) => _after(value, _stock);

  static String? _after(String? value, String prefix) =>
      value != null && value.startsWith(prefix)
      ? value.substring(prefix.length)
      : null;
}

/// One row of `finance_items`: a small document that belongs to a profile.
///
/// The rows of a profile are few and always read together, so one table keeps
/// backups, restores and profile deletion complete by construction.
abstract class FinanceItem {
  FinanceItem(this.id, {this.position = 0, this.profileId});

  static String newId() => const Uuid().v4();

  /// Unique within the profile. Items that exist once, or once per month, use
  /// a fixed id, so writing them twice cannot duplicate them.
  final String id;

  /// Order chosen by the user, or order of entry.
  int position;
  int? profileId;

  String get kind;
  Map<String, dynamic> get data;

  Map<String, dynamic> toMap() => {
    'id': id,
    'profile_id': profileId,
    'kind': kind,
    'position': position,
    'data': jsonEncode(data),
  };

  /// Throws a [FormatException] when [map] is not a finance row. A kind this
  /// version does not know is kept as it is, so backups never drop it.
  static FinanceItem fromMap(Map<String, dynamic> map) {
    final (id, kind, raw) = (map['id'], map['kind'], map['data']);
    if (id is! String || id.isEmpty || kind is! String || raw is! String) {
      throw const FormatException('Invalid finance item');
    }
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid finance item');
    }
    final item = switch (kind) {
      SavingsAccount.kindName => SavingsAccount._from(data),
      Fund.kindName => Fund._from(id, data),
      FundMove.kindName => FundMove._from(id, data),
      Wish.kindName => Wish._from(id, data),
      Milestone.kindName => Milestone._from(id, data),
      Stock.kindName => Stock._from(id, data),
      Trade.kindName => Trade._from(id, data),
      OtherAsset.kindName => OtherAsset._from(id, data),
      _ => UnknownItem(id, kind, data),
    };
    final position = map['position'];
    return item
      ..position = position is int ? position : 0
      ..profileId = map['profile_id'] as int?;
  }
}

class UnknownItem extends FinanceItem {
  UnknownItem(super.id, this.kind, this.data);

  @override
  final String kind;
  @override
  final Map<String, dynamic> data;
}

double _amount(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : 0;
double? _amountOrNull(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
String _text(Object? value) => value is String ? value : '';
DateTime _day(Object? value) => parseDay(value) ?? DateTime(1970);

/// Total deposits, followed from [since] on with the recorded entries.
class SavingsAccount extends FinanceItem {
  SavingsAccount({
    required this.base,
    required this.since,
    required this.checkedOn,
    this.monthlyIncome = 0,
  }) : super(itemId);

  static const kindName = 'account', itemId = 'account';

  /// Deposits at the start of [since], before that day's entries. Null while
  /// only a plan exists and the amount was never entered.
  double? base;
  DateTime since;

  /// Day the user last compared the amount with the bank.
  DateTime checkedOn;
  double monthlyIncome;

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'base': base,
    'since': dayText(since),
    'checked_on': dayText(checkedOn),
    'monthly_income': monthlyIncome,
  };

  static SavingsAccount _from(Map<String, dynamic> d) => SavingsAccount(
    base: _amountOrNull(d['base']),
    since: _day(d['since']),
    checkedOn: _day(d['checked_on']),
    monthlyIncome: _amount(d['monthly_income']),
  );
}

/// Money set aside for one purpose. The emergency fund is the one with
/// [reserveId].
class Fund extends FinanceItem {
  Fund(
    super.id, {
    this.name = '',
    String? sticker,
    this.monthly = 0,
    DateTime? monthlyFrom,
    this.target,
    Map<String, DateTime>? categories,
    this.resetsFrom,
    this.targetMonths = 6,
    required this.startedOn,
    super.position,
  }) : sticker = sticker ?? 'jar',
       monthlyFrom = monthlyFrom ?? startedOn,
       categories = categories ?? {};

  factory Fund.reserve(DateTime startedOn) =>
      Fund(reserveId, sticker: 'umbrella', startedOn: startedOn);

  static const kindName = 'fund', reserveId = 'reserve';

  String name;
  String sticker;

  /// Set aside when the salary of a month arrives.
  double monthly;

  /// No month before this day is filled in afterwards.
  DateTime monthlyFrom;
  double? target;

  /// Expense categories this fund pays for, each from its own day on, so
  /// linking a category never rewrites the past.
  Map<String, DateTime> categories;

  /// When set, what is left at the end of each month from this day on goes
  /// back to savings instead of adding up.
  DateTime? resetsFrom;

  /// Emergency fund only: months of usual spending it should cover.
  int targetMonths;
  DateTime startedOn;

  bool get isReserve => id == reserveId;
  bool get resets => resetsFrom != null;

  bool paysFor(String? category, DateTime day) {
    final from = categories[category];
    return from != null && !day.isBefore(from);
  }

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'name': name,
    'sticker': sticker,
    'monthly': monthly,
    'monthly_from': dayText(monthlyFrom),
    'target': target,
    'categories': {
      for (final MapEntry(:key, :value) in categories.entries)
        key: dayText(value),
    },
    'resets_from': resetsFrom == null ? null : dayText(resetsFrom!),
    'target_months': targetMonths,
    'started_on': dayText(startedOn),
  };

  static Fund _from(String id, Map<String, dynamic> d) {
    final categories = d['categories'];
    final months = d['target_months'];
    return Fund(
      id,
      name: _text(d['name']),
      sticker: _sticker(d['sticker'], 'jar'),
      monthly: _amount(d['monthly']),
      monthlyFrom: _day(d['monthly_from']),
      target: _amountOrNull(d['target']),
      categories: {
        if (categories is Map<String, dynamic>)
          for (final MapEntry(:key, :value) in categories.entries)
            key: _day(value),
      },
      resetsFrom: parseDay(d['resets_from']),
      targetMonths: months is int && months > 0 ? months : 6,
      startedOn: _day(d['started_on']),
    );
  }
}

/// Pictures are asset names, so a file from outside must not choose its own.
String _sticker(Object? value, String fallback) =>
    value is String && StickerCatalog.ids.contains(value) ? value : fallback;

enum MoveReason { plan, manual, release }

/// Money entering (positive) or leaving a fund without being earned or spent.
class FundMove extends FinanceItem {
  FundMove(
    super.id, {
    required this.fundId,
    required this.amount,
    required this.day,
    this.reason = MoveReason.manual,
    super.position,
  });

  static const kindName = 'move';

  static String planId(String fundId, DateTime month) =>
      'plan:$fundId:${dayText(month)}';
  static String releaseId(String fundId, DateTime month) =>
      'release:$fundId:${dayText(month)}';

  final String fundId;
  final double amount;
  final DateTime day;
  final MoveReason reason;

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'fund': fundId,
    'amount': amount,
    'day': dayText(day),
    'reason': reason.name,
  };

  static FundMove _from(String id, Map<String, dynamic> d) => FundMove(
    id,
    fundId: _text(d['fund']),
    amount: _amount(d['amount']),
    day: _day(d['day']),
    reason: MoveReason.values.asNameMap()[d['reason']] ?? MoveReason.manual,
  );
}

class Wish extends FinanceItem {
  Wish(
    super.id, {
    required this.name,
    required this.price,
    String? sticker,
    this.fundId,
    this.boughtOn,
    super.position,
  }) : sticker = sticker ?? 'gift';

  static const kindName = 'wish';

  String name;
  String sticker;
  double price;

  /// Fund that will pay for it; null means general savings.
  String? fundId;
  DateTime? boughtOn;

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'name': name,
    'sticker': sticker,
    'price': price,
    'fund': fundId,
    'bought_on': boughtOn == null ? null : dayText(boughtOn!),
  };

  static Wish _from(String id, Map<String, dynamic> d) => Wish(
    id,
    name: _text(d['name']),
    price: _amount(d['price']),
    sticker: _sticker(d['sticker'], 'gift'),
    fundId: d['fund'] is String ? d['fund'] as String : null,
    boughtOn: parseDay(d['bought_on']),
  );
}

enum MilestoneGoal { assets, reserve, dividends, custom }

class Milestone extends FinanceItem {
  Milestone(
    super.id, {
    required this.goal,
    this.target = 0,
    this.name = '',
    this.reachedOn,
    this.celebrated = false,
    super.position,
  });

  static const kindName = 'milestone';

  final MilestoneGoal goal;
  final double target;

  /// Only for [MilestoneGoal.custom]; the others are named by their target.
  final String name;

  /// Once reached it stays reached, even if amounts drop later.
  DateTime? reachedOn;
  bool celebrated;

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'goal': goal.name,
    'target': target,
    'name': name,
    'reached_on': reachedOn == null ? null : dayText(reachedOn!),
    'celebrated': celebrated,
  };

  static Milestone _from(String id, Map<String, dynamic> d) => Milestone(
    id,
    goal: MilestoneGoal.values.asNameMap()[d['goal']] ?? MilestoneGoal.custom,
    target: _amount(d['target']),
    name: _text(d['name']),
    reachedOn: parseDay(d['reached_on']),
    celebrated: d['celebrated'] == true,
  );
}

/// A share or fund the user holds or held. Its id is the trading symbol.
class Stock extends FinanceItem {
  Stock(
    super.id, {
    this.name = '',
    this.price,
    this.pricedOn,
    super.position,
  });

  static const kindName = 'stock';

  String name;

  /// Closing price of [pricedOn], downloaded or typed by the user.
  double? price;
  DateTime? pricedOn;

  /// Taiwanese exchange-traded funds have codes that start with 00.
  bool get isEtf => id.startsWith('00');
  String get label => name.isEmpty ? id : '$id $name';

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'name': name,
    'price': price,
    'priced_on': pricedOn == null ? null : dayText(pricedOn!),
  };

  static Stock _from(String id, Map<String, dynamic> d) => Stock(
    id,
    name: _text(d['name']),
    price: _amountOrNull(d['price']),
    pricedOn: parseDay(d['priced_on']),
  );
}

/// [owned] registers shares bought before: they never touched the deposits
/// that are followed here.
enum TradeSide { buy, sell, owned }

class Trade extends FinanceItem {
  Trade(
    super.id, {
    required this.symbol,
    required this.side,
    required this.shares,
    required this.price,
    this.fees = 0,
    required this.day,
    super.position,
  });

  static const kindName = 'trade';

  final String symbol;
  final TradeSide side;
  final double shares;
  final double price;

  /// Commission and tax together.
  final double fees;
  final DateTime day;

  /// What the trade does to the deposits.
  double get cash => switch (side) {
    TradeSide.buy => -toCents(shares * price + fees),
    TradeSide.sell => toCents(shares * price - fees),
    TradeSide.owned => 0,
  };

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'symbol': symbol,
    'side': side.name,
    'shares': shares,
    'price': price,
    'fees': fees,
    'day': dayText(day),
  };

  static Trade _from(String id, Map<String, dynamic> d) => Trade(
    id,
    symbol: _text(d['symbol']),
    side: TradeSide.values.asNameMap()[d['side']] ?? TradeSide.owned,
    shares: _amount(d['shares']),
    price: _amount(d['price']),
    fees: _amount(d['fees']),
    day: _day(d['day']),
  );
}

/// Anything else worth counting, updated by hand.
class OtherAsset extends FinanceItem {
  OtherAsset(
    super.id, {
    required this.name,
    required this.value,
    required this.updatedOn,
    super.position,
  });

  static const kindName = 'asset';

  String name;
  double value;
  DateTime updatedOn;

  @override
  String get kind => kindName;
  @override
  Map<String, dynamic> get data => {
    'name': name,
    'value': value,
    'updated_on': dayText(updatedOn),
  };

  static OtherAsset _from(String id, Map<String, dynamic> d) => OtherAsset(
    id,
    name: _text(d['name']),
    value: _amount(d['value']),
    updatedOn: _day(d['updated_on']),
  );
}

/// Changes that must be stored together or not at all.
class FinanceChange {
  const FinanceChange({
    this.save = const [],
    this.delete = const [],
    this.keepExisting = false,
    this.settle = const [],
    this.budget,
  });

  final List<FinanceItem> save;
  final List<String> delete;

  /// Leaves rows that already exist untouched instead of replacing them.
  final bool keepExisting;

  /// Entries a fund paid until now get a fixed source before the fund
  /// changes, so the change does not rewrite them.
  final List<FundSettlement> settle;

  /// The monthly budget is part of the plan, so both are saved together.
  final Budget? budget;
}

/// Entries paid by [fundId] become [allocation]. With [category] only the
/// ones the fund paid automatically because of that category.
typedef FundSettlement = ({String fundId, String? category, String allocation});
