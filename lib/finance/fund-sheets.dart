import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// One line about a fund: what it pays for and how it grows.
String fundNote(FundStatus status) {
  final fund = status.fund;
  return [
    if (fund.categories.isNotEmpty)
      'Pays for %s'.i18n.fill([fund.categories.keys.join('、')]),
    if (fund.monthly > 0) '+%s a month'.i18n.fill([shownMoney(fund.monthly)]),
    if (fund.target != null) 'Goal %s'.i18n.fill([shownMoney(fund.target!)]),
  ].join(' · ');
}

/// Asks what the bank says and starts following it from there.
class CashSheet extends StatefulWidget {
  const CashSheet({super.key, required this.summary});

  final FinanceSummary summary;

  @override
  State<CashSheet> createState() => _CashSheetState();
}

class _CashSheetState extends State<CashSheet> {
  late final _known = widget.summary.isTracking;
  late final _amount = TextEditingController(
    text: _known ? amountText(widget.summary.cash) : '',
  );
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = typedAmount(_amount);
    if (amount == null || _saving) return;
    setState(() => _saving = true);
    final saved = await tryFinance(
      context,
      () => FinanceService.setCash(widget.summary, amount),
    );
    if (!mounted) return;
    saved ? Navigator.pop(context, true) : setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final amount = typedAmount(_amount);
    final difference = amount == null || !_known
        ? 0.0
        : amount - widget.summary.cash;
    return FinanceSheet(
      title: _known ? 'Check my savings'.i18n : 'Enter my savings'.i18n,
      text: _known
          ? 'Compare with your bank now and then. A difference goes to general savings.'.i18n
          : 'Add up your bank accounts and cash. Your entries keep it up to date from now on.'.i18n,
      children: [
        SheetField(
          controller: _amount,
          label: 'What you really have now'.i18n,
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        if (difference.abs() >= .005)
          Text(
            difference > 0
                ? '%s more than recorded'.i18n.fill([shownMoney(difference)])
                : '%s less than recorded'.i18n.fill([shownMoney(-difference)]),
            style: TextStyle(color: AstraColors.of(context).muted),
          ),
        SheetButton(
          label: 'Save'.i18n,
          onTap: amount == null || _saving ? null : _save,
        ),
      ],
    );
  }
}

/// How a salary is divided, in words and numbers.
class SplitSheet extends StatelessWidget {
  const SplitSheet({super.key, required this.summary});

  final FinanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final s = summary;
    return FinanceSheet(
      title: 'How it is split'.i18n,
      children: [
        if (s.monthlyIncome > 0) ...[
          InfoRow('Monthly income'.i18n, shownMoney(s.monthlyIncome)),
          ShareBar(planParts(s, colors)),
          const SizedBox(height: 8),
          for (final (color, label, amount) in [
            (colors.budgetColor, 'Monthly budget'.i18n, s.budgetTarget),
            (colors.savingsColor, 'General savings'.i18n, s.intoSavings),
            (colors.fundsColor, 'Funds'.i18n, s.intoFunds),
            (colors.reserveColor, 'Emergency fund'.i18n, s.intoReserve),
          ])
            MoneyRow(color: color, title: label, amount: shownMoney(amount)),
          const SizedBox(height: 10),
        ],
        for (final (i, text) in [
          'When your salary is entered, the funds and the emergency fund get their share. The rest stays in savings.'.i18n,
          'Everyday expenses use the monthly budget. Categories linked to a fund are paid by the fund and leave the budget alone.'.i18n,
          'Whatever is left of the budget at the end of the month becomes savings.'.i18n,
        ].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('${i + 1}. $text'),
          ),
      ],
    );
  }
}

/// The plan as parts of one bar.
List<(Color, double)> planParts(FinanceSummary s, AstraColors colors) => [
  (colors.budgetColor, s.budgetTarget),
  (colors.savingsColor, s.intoSavings),
  (colors.fundsColor, s.intoFunds),
  (colors.reserveColor, s.intoReserve),
];

/// Explains the rest amount, and hands it out.
class SavingsSheet extends StatelessWidget {
  const SavingsSheet({super.key, required this.summary});

  final FinanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return FinanceSheet(
      title: 'General savings'.i18n,
      text: 'What is left after everything that has a purpose.'.i18n,
      children: [
        InfoRow('Deposits'.i18n, shownMoney(s.cash)),
        if (s.budgetTarget > 0)
          InfoRow('Left to spend this month'.i18n, shownMoney(-s.spendable)),
        if (s.upcoming > 0)
          InfoRow(
            'Entered for later this month'.i18n,
            shownMoney(-s.upcoming),
          ),
        if (s.funds.isNotEmpty)
          InfoRow('Funds'.i18n, shownMoney(-s.inFunds)),
        InfoRow('Emergency fund'.i18n, shownMoney(-s.reserveBalance)),
        const Divider(),
        InfoRow('General savings'.i18n, shownMoney(s.savings), strong: true),
        const SizedBox(height: 10),
        if (s.savings > 0) ...[
          Text('Move some to'.i18n),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final fund in [
                for (final status in s.funds) status.fund,
                s.reserve?.fund ?? Fund.reserve(s.today),
              ])
                PillButton(
                  label: fundName(fund),
                  onTap: () async {
                    final moved = await showFinanceSheet<bool>(
                      context,
                      MoveSheet(summary: s, fund: fund, into: true),
                    );
                    if (context.mounted && (moved ?? false)) {
                      Navigator.pop(context, true);
                    }
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Moves money between general savings and one fund.
class MoveSheet extends StatefulWidget {
  const MoveSheet({
    super.key,
    required this.summary,
    required this.fund,
    required this.into,
  });

  final FinanceSummary summary;
  final Fund fund;
  final bool into;

  @override
  State<MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends State<MoveSheet> {
  final _amount = TextEditingController();
  bool _saving = false;

  double get _limit => widget.into
      ? math.max(0, widget.summary.savings)
      : widget.summary.fund(widget.fund.id)?.balance ?? 0;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(double amount) async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await tryFinance(
      context,
      () => FinanceService.move(
        widget.summary,
        widget.fund,
        widget.into ? amount : -amount,
      ),
    );
    if (!mounted) return;
    saved ? Navigator.pop(context, true) : setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final amount = typedAmount(_amount);
    final tooMuch = amount != null && amount > _limit;
    return FinanceSheet(
      title: widget.into
          ? 'Put into %s'.i18n.fill([fundName(widget.fund)])
          : 'Take out of %s'.i18n.fill([fundName(widget.fund)]),
      text: widget.into
          ? 'It comes from general savings and is not an expense.'.i18n
          : 'It returns to general savings and is not income.'.i18n,
      children: [
        SheetField(
          controller: _amount,
          label: 'Amount'.i18n,
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        Text(
          'Up to %s'.i18n.fill([shownMoney(_limit)]),
          style: TextStyle(
            color: tooMuch
                ? Theme.of(context).colorScheme.error
                : AstraColors.of(context).muted,
          ),
        ),
        SheetButton(
          label: widget.into ? 'Put in'.i18n : 'Take out'.i18n,
          onTap: amount == null || amount <= 0 || tooMuch || _saving
              ? null
              : () => _save(amount),
        ),
      ],
    );
  }
}

enum _FundAction { putIn, takeOut, edit, delete }

/// Shows one fund and runs what the user chooses there. True when it changed.
Future<bool> openFund(
  BuildContext context,
  FinanceSummary summary,
  FundStatus status,
) async {
  final action = await showFinanceSheet<_FundAction>(
    context,
    _FundSheet(summary: summary, status: status),
  );
  if (!context.mounted || action == null) return false;
  switch (action) {
    case _FundAction.putIn || _FundAction.takeOut:
      return await showFinanceSheet<bool>(
            context,
            MoveSheet(
              summary: summary,
              fund: status.fund,
              into: action == _FundAction.putIn,
            ),
          ) ??
          false;
    case _FundAction.edit:
      return await showFinanceSheet<Fund>(
            context,
            FundForm(summary, fund: status.fund),
          ) !=
          null;
    case _FundAction.delete:
      final confirmed = await confirmDelete(
        context,
        'Delete %s?'.i18n.fill([status.fund.name]),
        '%s returns to general savings. Entries it paid are kept.'.i18n.fill([
          shownMoney(status.balance),
        ]),
      );
      if (!confirmed || !context.mounted) return false;
      return tryFinance(
        context,
        () => FinanceService.deleteFund(summary, status.fund),
      );
  }
}

class _FundSheet extends StatelessWidget {
  const _FundSheet({required this.summary, required this.status});

  final FinanceSummary summary;
  final FundStatus status;

  @override
  Widget build(BuildContext context) {
    final fund = status.fund;
    final months = status.monthsUntilTarget;
    final wishes = summary.wishes.where((w) => w.payer?.id == fund.id);
    return FinanceSheet(
      title: fund.name,
      children: [
        InfoRow('In it now'.i18n, shownMoney(status.balance), strong: true),
        InfoRow('From each salary'.i18n, shownMoney(fund.monthly)),
        if (fund.target != null)
          InfoRow(
            'Goal %s'.i18n.fill([shownMoney(fund.target!)]),
            switch (months) {
              0 => 'Reached'.i18n,
              null => 'Set a monthly amount to see when'.i18n,
              _ => 'Full in %s'.i18n.fill([shownMonth(context, months)]),
            },
          ),
        InfoRow(
          'Pays automatically for'.i18n,
          fund.categories.isEmpty
              ? 'Nothing'.i18n
              : fund.categories.keys.join('、'),
        ),
        InfoRow(
          'Left at the end of the month'.i18n,
          fund.resets ? 'Returns to savings'.i18n : 'Adds up'.i18n,
        ),
        for (final wish in wishes)
          InfoRow(
            'Wish: %s'.i18n.fill([wish.wish.name]),
            wishNote(context, wish, short: true),
          ),
        FundHistory(status),
        _FundButtons(canTakeOut: status.balance > 0, own: true),
      ],
    );
  }
}

/// The last changes of a fund.
class FundHistory extends StatelessWidget {
  const FundHistory(this.status, {super.key});

  final FundStatus status;

  @override
  Widget build(BuildContext context) {
    final events = status.events.reversed
        .where((event) => event.amount != 0)
        .take(6);
    if (events.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardTitle('Latest changes'.i18n),
        for (final event in events)
          InfoRow(
            '${shownDay(context, event.day)}  ${switch (event.move?.reason) {
              MoveReason.plan => 'Monthly plan'.i18n,
              MoveReason.release => 'Returned at the end of the month'.i18n,
              MoveReason.manual => event.amount > 0 ? 'Put in'.i18n : 'Take out'.i18n,
              null => event.record?.title ?? event.record?.category?.name ?? '',
            }}',
            signedMoney(event.amount),
          ),
      ],
    );
  }
}

class _FundButtons extends StatelessWidget {
  const _FundButtons({required this.canTakeOut, required this.own});

  final bool canTakeOut;

  /// Whether the user made this fund, and can change or delete it.
  final bool own;

  @override
  Widget build(BuildContext context) {
    Widget button(String label, _FundAction action, {bool enabled = true}) =>
        OutlinedButton(
          onPressed: enabled ? () => Navigator.pop(context, action) : null,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: Text(label),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          button('Put in'.i18n, _FundAction.putIn),
          button('Take out'.i18n, _FundAction.takeOut, enabled: canTakeOut),
          if (own) ...[
            button('Edit'.i18n, _FundAction.edit),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, _FundAction.delete),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: Text('Delete'.i18n),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows the emergency fund. True when something changed.
Future<bool> openReserve(BuildContext context, FinanceSummary summary) async {
  final fund = summary.reserve?.fund ?? Fund.reserve(summary.today);
  final months = fund.targetMonths;
  final action = await showFinanceSheet<_FundAction>(
    context,
    _ReserveSheet(summary: summary, fund: fund),
  );
  var changed = false;
  if (fund.targetMonths != months && context.mounted) {
    changed = await tryFinance(context, () => FinanceService.save([fund]));
  }
  if (!context.mounted || action == null) return changed;
  final moved = await showFinanceSheet<bool>(
    context,
    MoveSheet(summary: summary, fund: fund, into: action == _FundAction.putIn),
  );
  return changed || (moved ?? false);
}

class _ReserveSheet extends StatefulWidget {
  const _ReserveSheet({required this.summary, required this.fund});

  final FinanceSummary summary;
  final Fund fund;

  @override
  State<_ReserveSheet> createState() => _ReserveSheetState();
}

class _ReserveSheetState extends State<_ReserveSheet> {
  @override
  Widget build(BuildContext context) {
    final s = widget.summary, fund = widget.fund;
    final covered = s.reserveMonths;
    final usual = s.usual;
    final target = usual == null ? null : usual.perMonth * fund.targetMonths;
    return FinanceSheet(
      title: 'Emergency fund'.i18n,
      text: usual == null
          ? 'After one full month of entries, this shows how long it lasts.'.i18n
          : 'Based on the %s you usually spend a month. What funds pay is not included.'.i18n.fill([
              shownMoney(usual.perMonth),
            ]),
      children: [
        InfoRow('In it now'.i18n, shownMoney(s.reserveBalance), strong: true),
        if (covered != null)
          InfoRow(
            'Covers'.i18n,
            '%s months'.i18n.fill([covered.toStringAsFixed(1)]),
          ),
        InfoRow('From each salary'.i18n, shownMoney(fund.monthly)),
        if (target != null)
          InfoRow(
            'Still missing'.i18n,
            shownMoney(math.max(0, target - s.reserveBalance)),
          ),
        const SizedBox(height: 8),
        AmountSlider(
          label: 'How long it should last'.i18n,
          value: fund.targetMonths.toDouble(),
          max: 24,
          step: 1,
          shown: '%s months'.i18n.fill(['${fund.targetMonths}']),
          onChanged: (value) => setState(
            () => fund.targetMonths = value.round().clamp(1, 24),
          ),
        ),
        if (s.reserve != null) FundHistory(s.reserve!),
        _FundButtons(canTakeOut: s.reserveBalance > 0, own: false),
      ],
    );
  }
}

/// Creates or changes a fund. Pops with it once saved.
class FundForm extends StatefulWidget {
  const FundForm(this.summary, {super.key, this.fund});

  final FinanceSummary summary;
  final Fund? fund;

  @override
  State<FundForm> createState() => _FundFormState();
}

class _FundFormState extends State<FundForm> {
  late final _name = TextEditingController(text: widget.fund?.name);
  late final _monthly = TextEditingController(
    text: amountText(widget.fund?.monthly),
  );
  late final _target = TextEditingController(
    text: amountText(widget.fund?.target),
  );
  late Set<String> _paysFor = {...?widget.fund?.categories.keys};
  late bool _resets = widget.fund?.resets ?? false;
  late bool _guess = widget.fund == null;
  List<Category> _categories = const [];
  String? _problem;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    final categories = await ServiceConfig.database.getCategoriesByType(
      CategoryType.expense,
    );
    if (!mounted) return;
    setState(() {
      _categories = [
        for (final category in categories.whereType<Category>())
          if (!category.isArchived || _paysFor.contains(category.name))
            category,
      ];
      _guessCategories();
    });
  }

  /// A "Travel fund" most likely pays for "Travel".
  void _guessCategories() {
    if (!_guess) return;
    final name = _name.text.toLowerCase();
    _paysFor = {
      for (final category in _categories)
        if (category.name!.isNotEmpty &&
            name.contains(category.name!.toLowerCase()))
          category.name!,
    };
  }

  @override
  void dispose() {
    _name.dispose();
    _monthly.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<void> _pickCategories() async {
    final chosen = {..._paysFor};
    await showFinanceSheet<void>(
      context,
      StatefulBuilder(
        builder: (context, update) => FinanceSheet(
          title: 'Pays automatically for'.i18n,
          text: 'New entries in these categories use the fund instead of the monthly budget. You can change it for each entry.'.i18n,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final category in _categories)
                  PillButton(
                    label: category.name!,
                    selected: chosen.contains(category.name),
                    onTap: () => update(
                      () => chosen.remove(category.name)
                          ? null
                          : chosen.add(category.name!),
                    ),
                  ),
              ],
            ),
            SheetButton(
              label: 'Done'.i18n,
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _paysFor = chosen;
      _guess = false;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final monthly = _monthly.text.trim().isEmpty ? 0.0 : typedAmount(_monthly);
    final target = _target.text.trim().isEmpty ? 0.0 : typedAmount(_target);
    final s = widget.summary;
    final taken = s.funds.any(
      (status) => status.fund.id != widget.fund?.id && status.fund.name == name,
    );
    final problem = name.isEmpty
        ? 'Enter a name'.i18n
        : taken
        ? 'This name is already used'.i18n
        : monthly == null || target == null
        ? 'Enter an amount'.i18n
        : monthly <= 0 && target <= 0
        ? 'Enter a monthly amount or a goal'.i18n
        : null;
    if (problem != null || _saving) return setState(() => _problem = problem);
    setState(() => _saving = true);
    final fund =
        widget.fund ??
        Fund(
          FinanceItem.newId(),
          startedOn: s.today,
          position: FinanceService.lastPosition(s.items.whereType<Fund>()),
        );
    fund
      ..name = name
      ..sticker = stickerForName(name, 'jar')
      ..target = target! > 0 ? target : null;
    if (_resets != fund.resets) fund.resetsFrom = _resets ? s.today : null;
    final saved = await tryFinance(
      context,
      () => FinanceService.saveFund(
        s,
        fund,
        categories: _paysFor,
        monthly: monthly,
      ),
    );
    if (!mounted) return;
    saved ? Navigator.pop(context, fund) : setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return FinanceSheet(
      title: widget.fund == null ? 'New fund'.i18n : 'Edit fund'.i18n,
      children: [
        SheetField(
          controller: _name,
          label: 'Name'.i18n,
          hint: 'For example: Travel fund'.i18n,
          number: false,
          onChanged: (_) => setState(_guessCategories),
        ),
        SheetField(controller: _monthly, label: 'From each salary'.i18n),
        SheetField(controller: _target, label: 'Goal (optional)'.i18n),
        MoneyRow(
          title: 'Pays automatically for'.i18n,
          subtitle: _paysFor.isEmpty ? 'Nothing'.i18n : _paysFor.join('、'),
          amount: '',
          onTap: _pickCategories,
        ),
        const SizedBox(height: 10),
        Text(
          'Left at the end of the month'.i18n,
          style: TextStyle(fontSize: 13.5, color: colors.muted),
        ),
        const SizedBox(height: 6),
        SegmentedPill<bool>(
          options: {
            false: 'Adds up'.i18n,
            true: 'Returns to savings'.i18n,
          },
          selected: _resets,
          onSelected: (value) => setState(() => _resets = value),
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _problem!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        SheetButton(label: 'Save'.i18n, onTap: _saving ? null : _save),
      ],
    );
  }
}

/// When a wish becomes affordable.
String wishNote(
  BuildContext context,
  WishStatus status, {
  bool short = false,
}) {
  final source = status.payer == null
      ? 'General savings'.i18n
      : status.payer!.name;
  final when = switch (status.months) {
    0 => 'You can buy it now'.i18n,
    null => '%s missing'.i18n.fill([shownMoney(status.missing)]),
    final months => 'Affordable in %s'.i18n.fill([shownMonth(context, months)]),
  };
  if (short) return when;
  return [
    source,
    if (status.months != null && status.months! > 0)
      '%s missing'.i18n.fill([shownMoney(status.missing)]),
    when,
  ].join(' · ');
}
