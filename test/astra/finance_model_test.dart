import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/finance/portfolio.dart';
import 'package:piggybank/finance/stock-prices.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final food = Category('Food', categoryType: CategoryType.expense);
  final trip = Category('Trip', categoryType: CategoryType.expense);
  final pay = Category('Pay', categoryType: CategoryType.income);
  final today = DateTime(2026, 6, 20);

  setUpAll(() async {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Asia/Taipei';
    SharedPreferences.setMockInitialValues({});
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
  });

  Record entry(double value, Category category, DateTime day, [String? from]) =>
      Record(
        value,
        null,
        category,
        // Noon in Taipei.
        DateTime.utc(day.year, day.month, day.day, 4),
        allocation: from,
      );
  Record spend(double value, int month, int day, [String? from]) =>
      entry(-value, food, DateTime(2026, month, day), from);
  Record salary(double value, int month, int day) =>
      entry(value, pay, DateTime(2026, month, day));

  FinanceSummary summary({
    List<FinanceItem> items = const [],
    List<Record> records = const [],
    double budget = 0,
    double left = 0,
    DateTime? now,
    int startDay = 1,
  }) => FinanceSummary(
    items: items,
    ledger: Ledger(records, const {}),
    now: now ?? today,
    budgetTarget: budget,
    budgetLeft: left,
    monthStartDay: startDay,
  );

  SavingsAccount account(double base, {DateTime? since, double income = 0}) =>
      SavingsAccount(
        base: base,
        since: since ?? DateTime(2026, 6, 1),
        checkedOn: DateTime(2026, 6, 1),
        monthlyIncome: income,
      );
  Fund fund(String id, {double monthly = 0, DateTime? from, double? target}) =>
      Fund(
        id,
        name: id,
        monthly: monthly,
        target: target,
        startedOn: from ?? DateTime(2026, 1, 1),
      );
  FundMove move(String fund, double amount, int month, int day) => FundMove(
    '$fund-$amount-$month-$day',
    fundId: fund,
    amount: amount,
    day: DateTime(2026, month, day),
  );

  group('deposits', () {
    test('follow entries from the check on, and nothing before it', () {
      final s = summary(
        items: [account(100000)],
        records: [spend(500, 5, 31), spend(1000, 6, 2), salary(60000, 6, 5)],
      );
      expect(s.cash, 159000);
    });

    test('checking the amount keeps the entries of that day correct', () {
      final before = [spend(300, 6, 20)];
      final base = summary(records: before).baseFor(50000);
      final items = [account(base, since: today)];
      // Already spent when the user looked at the bank.
      expect(summary(items: items, records: before).cash, 50000);
      // Entered afterwards.
      expect(
        summary(items: items, records: [...before, spend(200, 6, 20)]).cash,
        49800,
      );
    });

    test('every coin has exactly one purpose', () {
      final s = summary(
        items: [
          account(200000),
          fund('Trip'),
          Fund.reserve(DateTime(2026)),
          move('Trip', 20000, 6, 1),
          move(Fund.reserveId, 90000, 6, 1),
        ],
        records: [
          spend(4000, 6, 3),
          entry(-5000, trip, DateTime(2026, 6, 4), 'fund:Trip'),
          spend(700, 6, 25),
        ],
        budget: 18000,
        left: 13300,
      );
      expect(s.cash, 191000);
      expect(s.inFunds, 15000);
      expect(s.reserveBalance, 90000);
      // Entered for later: still in the bank, no longer free.
      expect(s.upcoming, 700);
      expect(s.savings, 191000 - 13300 - 700 - 15000 - 90000);
    });

    test('an exceeded budget is covered by savings', () {
      final s = summary(items: [account(1000)], budget: 500, left: -200);
      expect(s.spendable, 0);
      expect(s.savings, 1000);
    });
  });

  group('funds', () {
    test('never go below zero: savings covers the rest', () {
      final s = summary(
        items: [account(50000), fund('Trip'), move('Trip', 1000, 6, 1)],
        records: [
          entry(-3000, trip, DateTime(2026, 6, 2), 'fund:Trip'),
        ],
      );
      expect(s.inFunds, 0);
      expect(s.savings, 47000);
      expect(
        summary(
          items: [...s.items, move('Trip', 500, 6, 3)],
          records: s.ledger.records,
        ).inFunds,
        500,
      );
    });

    test('are filled once per month, when the salary arrives', () {
      final items = [
        account(0, income: 60000),
        fund('Trip', monthly: 4000, from: DateTime(2026, 4, 10)),
      ];
      final records = [
        // Before the fund existed.
        salary(60000, 4, 5),
        salary(60000, 5, 5),
        // Interest is not a salary.
        salary(30, 6, 1),
        salary(60000, 6, 5),
        // Not here yet.
        salary(60000, 6, 25),
      ];
      final due = summary(items: items, records: records).settlement();
      expect(due.save.cast<FundMove>().map((m) => (m.day, m.amount)), [
        (DateTime(2026, 5, 5), 4000),
        (DateTime(2026, 6, 5), 4000),
      ]);
      final settled = summary(items: [...items, ...due.save], records: records);
      expect(settled.inFunds, 8000);
      expect(settled.settlement().save, isEmpty);
      expect(settled.settlement().delete, isEmpty);
    });

    test('give the month back when its salary entry is removed', () {
      final items = [account(0, income: 60000), fund('Trip', monthly: 4000)];
      final due = summary(
        items: items,
        records: [salary(60000, 6, 5)],
      ).settlement();
      final undone = summary(items: [...items, ...due.save]).settlement();
      expect(undone.delete, [due.save.single.id]);
    });

    test('that start over return what is left at the end of the month', () {
      final fun = fund('Fun', monthly: 2000)
        ..resetsFrom = DateTime(2026, 4, 1);
      final items = [
        account(0, income: 60000),
        fun,
        for (final month in [4, 5, 6])
          FundMove(
            FundMove.planId('Fun', DateTime(2026, month)),
            fundId: 'Fun',
            amount: 2000,
            day: DateTime(2026, month, 5),
          ),
      ];
      final records = [
        for (final month in [4, 5, 6]) salary(60000, month, 5),
        spend(500, 4, 9, 'fund:Fun'),
      ];
      final due = summary(items: items, records: records).settlement();
      expect(due.save.cast<FundMove>().map((m) => (m.day, m.amount)), [
        (DateTime(2026, 4, 30), -1500),
        (DateTime(2026, 5, 31), -2000),
      ]);
      final settled = summary(items: [...items, ...due.save], records: records);
      expect(settled.inFunds, 2000);
      expect(settled.settlement().save, isEmpty);
    });

    test('follow months that start on another day', () {
      for (final startDay in [1, 5, 28, 31]) {
        var month = monthOf(DateTime(2026, 1, 15), startDay);
        final seen = <DateTime>{month};
        for (var i = 0; i < 24; i++) {
          final next = nextMonth(month, startDay);
          expect(next.difference(month).inDays, inInclusiveRange(27, 33));
          expect(seen.add(next), isTrue);
          month = next;
        }
      }
    });
  });

  group('usual spending', () {
    test('leaves out what funds pay, and months without entries', () {
      final s = summary(
        items: [
          account(120000),
          Fund.reserve(DateTime(2026)),
          move(Fund.reserveId, 60000, 6, 1),
          fund('Trip')..categories['Trip'] = DateTime(2026, 6, 1),
        ],
        records: [
          spend(20000, 5, 3),
          spend(10000, 4, 3),
          // Paid by the fund today, so not part of everyday life before either.
          entry(-50000, trip, DateTime(2026, 5, 9)),
          // Paid from savings on purpose.
          spend(9000, 5, 9, Allocation.savings),
          // Too old, and unfinished.
          spend(99999, 11 - 12, 3),
          spend(99999, 6, 3),
        ],
      );
      expect(s.usual!.perMonth, 15000);
      expect(s.usual!.months, 2);
      expect(s.reserveMonths, 4);
      expect(s.reserveTarget, 90000);
    });

    test('is unknown at first instead of zero', () {
      final s = summary(items: [account(1000)], records: [spend(5, 6, 1)]);
      expect(s.usual, isNull);
      expect(s.reserveMonths, isNull);
      expect(s.monthsCovered, isNull);
    });
  });

  test('wishes with the same source queue up, others do not wait', () {
    Wish wish(String name, double price, [String? from]) =>
        Wish(name, name: name, price: price, fundId: from);
    List<int?> months(List<Wish> wishes) => [
      for (final status in summary(
        items: [
          account(10000, income: 50000),
          fund('Trip', monthly: 4000),
          move('Trip', 8000, 6, 1),
          ...wishes,
        ],
        budget: 36000,
      ).wishes)
        status.months,
    ];

    // Savings holds 2000 and grows by 10000 a month.
    final phone = wish('Phone', 20000), chair = wish('Chair', 5000);
    expect(months([phone, chair]), [2, 3]);
    expect(months([chair, phone]), [1, 3]);
    expect(months([phone, wish('Okinawa', 20000, 'Trip')]), [2, 3]);
    expect(months([wish('Book', 500)]), [0]);
  });

  group('portfolio', () {
    var next = 0;
    Trade trade(TradeSide side, double shares, double price, double fees) =>
        Trade(
          '${next++}',
          symbol: '0050',
          side: side,
          shares: shares,
          price: price,
          fees: fees,
          day: DateTime(2026, 6, 10),
          position: next,
        );

    test('uses the moving average with fees, and keeps realized results', () {
      final items = [
        account(300000),
        Stock('0050', price: 120, pricedOn: today),
        trade(TradeSide.owned, 1000, 80, 0),
        trade(TradeSide.buy, 1000, 100, 200),
        trade(TradeSide.sell, 500, 110, 300),
      ];
      final s = summary(items: items);
      final holding = s.portfolio.holdings.single;
      expect(holding.shares, 1500);
      expect(holding.cost, 135150);
      expect(holding.realized, 55000 - 300 - 45050);
      expect(s.portfolio.gain, 180000 - 135150);
      // Shares owned before never touched the deposits.
      expect(s.cash, 300000 - 100200 + 54700);
      expect(s.totalAssets, s.cash + 180000);
    });

    test('selling everything leaves no cost behind', () {
      final p = summary(
        items: [
          trade(TradeSide.buy, 3, 33.33, 1),
          trade(TradeSide.sell, 3, 40, 1),
        ],
      ).portfolio;
      expect(p.holdings, isEmpty);
      expect(p.cost, 0);
      expect(p.realized, toCents(119 - 100.99));
    });

    test('refuses to sell more than is held', () {
      expect(
        Portfolio.isPossible([
          trade(TradeSide.buy, 10, 5, 0),
          trade(TradeSide.sell, 11, 5, 0),
        ]),
        isFalse,
      );
    });

    test('counts dividends by category or by linked stock', () {
      final dividend = Category('股息', categoryType: CategoryType.income);
      final p = summary(
        records: [
          entry(900, dividend, DateTime(2026, 3, 1), 'stock:0050'),
          entry(100, dividend, DateTime(2026, 4, 1)),
          entry(500, dividend, DateTime(2025, 4, 1)),
          entry(60000, pay, DateTime(2026, 4, 1)),
        ],
      ).portfolio;
      expect(p.dividendsIn(2026), 1000);
      expect(p.dividendsIn(2026, month: 3), 900);
      expect(p.dividends, 1500);
      expect(p.dividendsBySymbol(2026).map((d) => d.symbol), ['0050', null]);
    });
  });

  test('milestones are reached by amounts, custom ones only by hand', () {
    final items = [
      account(100000),
      Milestone('a', goal: MilestoneGoal.assets, target: 100000),
      Milestone('b', goal: MilestoneGoal.assets, target: 100001),
      Milestone('c', goal: MilestoneGoal.custom, name: 'Loan'),
    ];
    expect(summary(items: items).newlyReached.map((m) => m.id), ['a']);
  });

  group('stock prices', () {
    Uint8List json(Object value) =>
        Uint8List.fromList(utf8.encode(jsonEncode(value)));
    Map<String, String> row(String code, String close, [String? date]) => {
      'Date': date ?? '1151222',
      'Code': code,
      'Name': 'ETF $code',
      'ClosingPrice': close,
    };
    Map<String, String> otc(String code, String close) => {
      'Date': '1151222',
      'SecuritiesCompanyCode': code,
      'CompanyName': code,
      'Close': close,
    };

    test('asks the second exchange only for what is missing', () async {
      final asked = <String>[];
      final prices = StockPrices(
        download: (address) async {
          expect(address.scheme, 'https');
          expect(address.query, isEmpty);
          asked.add(address.host);
          return asked.length == 1
              ? json([row('0050', '1,090.45')])
              : json([otc('8069', '148.00')]);
        },
      );
      expect((await prices.fetch({'0050'}))['0050']!.price, 1090.45);
      expect(asked, hasLength(1));
      asked.clear();
      final both = await prices.fetch({'0050', '8069', 'NONE'});
      expect(both.keys, ['0050', '8069']);
      expect(both['8069']!.day, DateTime(2026, 12, 22));
    });

    test('ignores rows without a usable price or date', () {
      final quotes = StockPrices.parse(
        json([
          row('A', ''),
          row('B', '--'),
          row('C', '0'),
          row('D', '-5'),
          row('E', '10', '1151332'),
          'noise',
          row('F', '10'),
        ]),
        {'A', 'B', 'C', 'D', 'E', 'F'},
        StockPrices.sources.first.$2,
      );
      expect(quotes.keys, ['F']);
      expect(
        () => StockPrices.parse(
          json({'error': true}),
          {'A'},
          StockPrices.sources.first.$2,
        ),
        throwsFormatException,
      );
    });
  });

  test('items survive being stored, and reject what is not an item', () {
    final items = <FinanceItem>[
      account(12.5, income: 3),
      fund('Trip', monthly: 5, target: 9)
        ..categories['Trip'] = today
        ..resetsFrom = today,
      move('Trip', -4, 6, 1),
      Wish('w', name: 'Phone', price: 7, fundId: 'Trip', boughtOn: today),
      Milestone('m', goal: MilestoneGoal.reserve, target: 6, reachedOn: today),
      Stock('0050', name: 'ETF', price: 9.5, pricedOn: today),
      Trade(
        't',
        symbol: '0050',
        side: TradeSide.sell,
        shares: 1.5,
        price: 2,
        fees: 1,
        day: today,
      ),
      OtherAsset('o', name: 'House', value: 8, updatedOn: today),
      UnknownItem('u', 'future', {'x': 1}),
    ];
    for (final item in items) {
      final row = (item..profileId = 1).toMap();
      expect(FinanceItem.fromMap(row).toMap(), row);
    }
    for (final data in ['[]', 'null', '{', null]) {
      expect(
        () => FinanceItem.fromMap({'id': 'x', 'kind': 'fund', 'data': data}),
        throwsFormatException,
      );
    }
    // A picture is an asset name: a file must not be able to choose a path.
    final fake = FinanceItem.fromMap({
      'id': 'x',
      'kind': 'fund',
      'data': '{"sticker":"../../secret"}',
    });
    expect((fake as Fund).sticker, 'jar');
  });
}
