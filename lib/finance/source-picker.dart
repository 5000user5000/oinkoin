import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/finance/money.dart';
import 'package:piggybank/finance/portfolio.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// What the entry pages need to offer a source: null when there is nothing to
/// choose, because neither a budget nor savings are in use.
class SourceContext {
  SourceContext({this.summary, required this.budget});

  /// Null while only a budget is used.
  final FinanceSummary? summary;
  final MonthlyBudget budget;

  static Future<SourceContext?> load() async {
    final items = await FinanceService.items();
    final budget = await MonthlyBudget.load();
    if (items.isEmpty) {
      return budget.budget == null ? null : SourceContext(budget: budget);
    }
    // Balances need the whole history, so only read it when they are shown.
    return SourceContext(summary: await FinanceService.load(), budget: budget);
  }

  List<FundStatus> get _funds => [
    ...?summary?.funds,
    if (summary?.reserve case final reserve?) reserve,
  ];

  /// The source used when the user does not choose one.
  String? automatic(Category? category, DateTime day) {
    if (category?.categoryType != CategoryType.expense) return null;
    for (final status in _funds) {
      if (status.fund.paysFor(category!.name, dayOf(day))) {
        return Allocation.fund(status.fund.id);
      }
    }
    return null;
  }

  FundStatus? fundOf(String? source) {
    final id = Allocation.fundOf(source);
    return id == null ? null : summary?.fund(id);
  }

  bool _isThisMonth(DateTime day) =>
      !day.isBefore(budget.cycle.start) && !day.isAfter(budget.cycle.end);

  /// Just the name of the source, for an entry that is already counted.
  String nameOf(String? source, {required bool expense}) {
    final symbol = Allocation.stockOf(source);
    if (symbol != null) return 'Dividend of %s'.i18n.fill([_stock(symbol)]);
    final fund = fundOf(source);
    final name = fund != null
        ? fundName(fund.fund)
        : !expense || (source != null && source != Allocation.budget)
        ? 'General savings'.i18n
        : budget.budget == null
        ? 'Everyday spending'.i18n
        : 'Monthly budget'.i18n;
    return '${expense ? 'Paid from'.i18n : 'Where it goes'.i18n}: $name';
  }

  /// One line under the amount: which money, and what remains of it.
  String describe({
    required bool expense,
    required String? source,
    required Category? category,
    required double amount,
    required DateTime day,
  }) {
    final fund = fundOf(source);
    if (!expense) {
      final symbol = Allocation.stockOf(source);
      if (symbol != null) return 'Dividend of %s'.i18n.fill([_stock(symbol)]);
      return fund != null
          ? 'Goes to %s'.i18n.fill([fundName(fund.fund)])
          : 'Goes to %s'.i18n.fill(['General savings'.i18n]);
    }
    if (fund != null) {
      final missing = amount - fund.balance;
      return missing > 0
          ? '%s pays, savings adds %s'.i18n.fill([
              fundName(fund.fund),
              shownMoney(missing),
            ])
          : '%s pays, %s left afterwards'.i18n.fill([
              fundName(fund.fund),
              shownMoney(-missing),
            ]);
    }
    final s = summary;
    if (source == Allocation.savings || Allocation.fundOf(source) != null) {
      return s == null || !s.isTracking
          ? 'Paid from general savings'.i18n
          : '%s pays, %s left afterwards'.i18n.fill([
              'General savings'.i18n,
              shownMoney(s.savings - amount),
            ]);
    }
    if (budget.budget == null || !_isThisMonth(day)) {
      return 'Everyday spending'.i18n;
    }
    final left = budget.left - amount;
    return left < 0
        ? 'From the budget, %s over'.i18n.fill([shownMoney(-left)])
        : 'From the budget, %s left afterwards'.i18n.fill([shownMoney(left)]);
  }

  String _stock(String symbol) =>
      summary?.items
          .whereType<Stock>()
          .where((stock) => stock.id == symbol)
          .firstOrNull
          ?.label ??
      symbol;

  /// Lets the user choose. Null when closed without a choice.
  Future<({String? source})?> pick(
    BuildContext context, {
    required bool expense,
    required Category? category,
    required String? selected,
    required DateTime day,
  }) {
    final auto = automatic(category, day);
    final colors = AstraColors.of(context);
    // Choosing what happens anyway keeps the entry automatic.
    void choose(BuildContext context, String? source) => Navigator.pop(
      context,
      (source: source == auto || (auto == null && source == Allocation.budget)
          ? null
          : source),
    );
    final current = selected ?? auto ?? (expense ? Allocation.budget : null);
    final dividend = Portfolio.isDividend(
      Record(0, null, category, DateTime.now().toUtc()),
    );
    return showFinanceSheet<({String? source})>(
      context,
      Builder(
        builder: (context) {
          Widget row(
            String? source,
            String name,
            double? amount,
            Color color, {
            String? text,
          }) => MoneyRow(
            color: color,
            title: name,
            subtitle: text,
            amount: amount == null ? '' : shownMoney(amount),
            onTap: () => choose(context, source),
            trailing: SizedBox.square(
              dimension: 32,
              child: source == current
                  ? Icon(
                      Icons.check,
                      color: colors.accent,
                      semanticLabel: 'Selected'.i18n,
                    )
                  : null,
            ),
          );
          final s = summary;
          final tracking = s != null && s.isTracking;
          return FinanceSheet(
            title: expense ? 'Paid from'.i18n : 'Where it goes'.i18n,
            text: expense
                ? 'Only the monthly budget is used up by everyday spending. Funds and savings are separate.'.i18n
                : null,
            children: [
              Rows([
                if (expense)
                  row(
                    Allocation.budget,
                    budget.budget == null
                        ? 'Everyday spending'.i18n
                        : 'Monthly budget'.i18n,
                    budget.budget == null ? null : math.max(0, budget.left),
                    colors.budgetColor,
                  ),
                row(
                  expense ? Allocation.savings : null,
                  'General savings'.i18n,
                  tracking ? s.savings : null,
                  colors.savingsColor,
                ),
                for (final status in _funds)
                  row(
                    Allocation.fund(status.fund.id),
                    fundName(status.fund),
                    status.balance,
                    status.fund.isReserve
                        ? colors.reserveColor
                        : colors.fundsColor,
                  ),
                if (!expense && dividend && s != null)
                  for (final holding in s.portfolio.holdings)
                    row(
                      Allocation.stock(holding.stock.id),
                      'Dividend of %s'.i18n.fill([holding.stock.label]),
                      null,
                      colors.chart[0],
                    ),
              ]),
            ],
          );
        },
      ),
    );
  }
}

/// The line on the entry pages that shows the source and opens the choices.
class SourceButton extends StatelessWidget {
  const SourceButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: ServiceConfig.privacyModeHiddenNotifier,
      builder: (context, _, __) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: colors.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Icon(Icons.expand_more, size: 20, color: colors.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
