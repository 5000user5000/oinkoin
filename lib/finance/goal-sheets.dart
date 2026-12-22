import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/finance/fund-sheets.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/theme/astra-colors.dart';

// Wishes

enum WishAction { changed, edit, buy }

/// One wish: its price, when it is affordable, and what to do with it.
class WishSheet extends StatefulWidget {
  const WishSheet({super.key, required this.summary, required this.status});

  final FinanceSummary summary;
  final WishStatus status;

  @override
  State<WishSheet> createState() => _WishSheetState();
}

class _WishSheetState extends State<WishSheet> {
  Future<void> _delete() async {
    final wish = widget.status.wish;
    final confirmed = await confirmDelete(
      context,
      'Delete %s?'.i18n.fill([wish.name]),
      'It is removed from the wish list.'.i18n,
    );
    if (!confirmed || !mounted) return;
    final deleted = await tryFinance(
      context,
      () => FinanceService.delete(wish),
    );
    if (deleted && mounted) Navigator.pop(context, WishAction.changed);
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final source = status.payer?.name ?? 'General savings'.i18n;
    return FinanceSheet(
      title: status.wish.name,
      children: [
        InfoRow('Price'.i18n, shownMoney(status.wish.price), strong: true),
        InfoRow('Paid from'.i18n, source),
        InfoRow('In it now'.i18n, shownMoney(status.available)),
        if (status.ahead > 0)
          InfoRow('Wishes that come first'.i18n, shownMoney(status.ahead)),
        if (status.missing > 0) ...[
          InfoRow('Still missing'.i18n, shownMoney(status.missing)),
          InfoRow(
            'Grows every month by'.i18n,
            shownMoney(math.max(0, status.monthly)),
          ),
        ],
        InfoRow(
          'When'.i18n,
          status.months == null
              ? 'Not known yet'.i18n
              : wishNote(context, status, short: true),
        ),
        SheetButton(
          label: 'Bought it, add the entry'.i18n,
          onTap: () => Navigator.pop(context, WishAction.buy),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: () => Navigator.pop(context, WishAction.edit),
                child: Text('Edit'.i18n),
              ),
            ),
            Expanded(
              child: TextButton(
                onPressed: _delete,
                child: Text(
                  'Delete'.i18n,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class WishForm extends StatefulWidget {
  const WishForm(this.summary, {super.key, this.wish});

  final FinanceSummary summary;
  final Wish? wish;

  @override
  State<WishForm> createState() => _WishFormState();
}

class _WishFormState extends State<WishForm> {
  late final _name = TextEditingController(text: widget.wish?.name);
  late final _price = TextEditingController(
    text: amountText(widget.wish?.price),
  );
  late String? _fundId = widget.wish?.fundId;

  /// Funds of the summary, and the ones made while this form is open.
  late final List<Fund> _funds = [
    for (final status in widget.summary.funds) status.fund,
  ];
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _newFund() async {
    final fund = await showFinanceSheet<Fund>(
      context,
      FundForm(widget.summary),
    );
    if (fund == null || !mounted) return;
    setState(() {
      _funds.add(fund);
      _fundId = fund.id;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = typedAmount(_price);
    if (name.isEmpty || price == null || price <= 0 || _saving) return;
    setState(() => _saving = true);
    final wish =
        widget.wish ??
        Wish(
          FinanceItem.newId(),
          name: name,
          price: price,
          position: FinanceService.lastPosition(
            widget.summary.items.whereType<Wish>(),
          ),
        );
    wish
      ..name = name
      ..price = price
      ..fundId = _fundId
      ..sticker = stickerForName(name, 'gift');
    final saved = await tryFinance(context, () => FinanceService.save([wish]));
    if (!mounted) return;
    saved ? Navigator.pop(context, true) : setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final price = typedAmount(_price);
    return FinanceSheet(
      title: widget.wish == null ? 'New wish'.i18n : 'Edit wish'.i18n,
      children: [
        SheetField(
          controller: _name,
          label: 'What would you like?'.i18n,
          hint: 'For example: Headphones'.i18n,
          number: false,
          autofocus: widget.wish == null,
          onChanged: (_) => setState(() {}),
        ),
        SheetField(
          controller: _price,
          label: 'Price'.i18n,
          onChanged: (_) => setState(() {}),
        ),
        Text('Paid from'.i18n),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PillButton(
              label: 'General savings'.i18n,
              selected: _fundId == null,
              onTap: () => setState(() => _fundId = null),
            ),
            for (final fund in _funds)
              PillButton(
                label: fund.name,
                selected: _fundId == fund.id,
                onTap: () => setState(() => _fundId = fund.id),
              ),
            PillButton(label: '＋ ${'New fund'.i18n}', onTap: _newFund),
          ],
        ),
        SheetButton(
          label: 'Save'.i18n,
          onTap: _name.text.trim().isEmpty || (price ?? 0) <= 0 || _saving
              ? null
              : _save,
        ),
      ],
    );
  }
}

class BoughtSheet extends StatelessWidget {
  const BoughtSheet(this.summary, {super.key});

  final FinanceSummary summary;

  @override
  Widget build(BuildContext context) => FinanceSheet(
    title: 'Bought'.i18n,
    children: [
      for (final wish in summary.boughtWishes)
        MoneyRow(
          sticker: wish.sticker,
          title: wish.name,
          subtitle: shownDay(context, wish.boughtOn!),
          amount: shownMoney(wish.price),
          trailing: IconButton(
            icon: const Icon(Icons.undo, size: 20),
            tooltip: 'Back to the wish list'.i18n,
            onPressed: () async {
              final saved = await tryFinance(
                context,
                () => FinanceService.save([wish..boughtOn = null]),
              );
              if (saved && context.mounted) Navigator.pop(context, true);
            },
          ),
        ),
    ],
  );
}

// Milestones

String _milestoneAmount(Milestone milestone, double value) =>
    milestone.goal == MilestoneGoal.reserve
    ? '%s months'.i18n.fill([
        value == value.roundToDouble()
            ? value.toStringAsFixed(0)
            : value.toStringAsFixed(1),
      ])
    : shownMoney(value);

String milestoneName(Milestone milestone) {
  final target = _milestoneAmount(milestone, milestone.target);
  return switch (milestone.goal) {
    MilestoneGoal.assets => 'Total assets of %s'.i18n.fill([target]),
    MilestoneGoal.reserve => 'Emergency fund for %s'.i18n.fill([target]),
    MilestoneGoal.dividends => '%s in dividends in one year'.i18n.fill([
      target,
    ]),
    MilestoneGoal.custom => milestone.name,
  };
}

/// Rounded down, so 100 % means that it is really there.
int milestonePercent(FinanceSummary summary, Milestone milestone) {
  if (milestone.reachedOn != null) return 100;
  final value = summary.progressOf(milestone) ?? 0;
  if (milestone.target <= 0) return 0;
  return (value / milestone.target * 100).floor().clamp(0, 100);
}

class MilestoneSheet extends StatelessWidget {
  const MilestoneSheet({
    super.key,
    required this.summary,
    required this.milestone,
  });

  final FinanceSummary summary;
  final Milestone milestone;

  @override
  Widget build(BuildContext context) {
    final value = summary.progressOf(milestone);
    final reached = milestone.reachedOn;
    Future<void> apply(Future<void> Function() action) async {
      final done = await tryFinance(context, action);
      if (done && context.mounted) Navigator.pop(context, true);
    }

    return FinanceSheet(
      title: milestoneName(milestone),
      text: reached != null
          ? 'Once reached it stays, even if the amount drops later.'.i18n
          : value == null
          ? 'You decide when this one is done.'.i18n
          : null,
      children: [
        if (reached != null)
          InfoRow('Reached on %s'.i18n.fill([shownDay(context, reached)]), ''),
        if (value != null) ...[
          InfoRow('Now'.i18n, _milestoneAmount(milestone, value)),
          if (reached == null)
            InfoRow(
              'Still missing'.i18n,
              _milestoneAmount(
                milestone,
                math.max(0, milestone.target - value),
              ),
            ),
        ],
        if (value == null && reached == null)
          SheetButton(
            label: 'It is done'.i18n,
            onTap: () => apply(
              () => FinanceService.save([
                milestone..reachedOn = summary.today,
              ]),
            ),
          ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => apply(() => FinanceService.delete(milestone)),
          child: Text(
            'Delete'.i18n,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
  }
}

class MilestoneForm extends StatefulWidget {
  const MilestoneForm(this.summary, {super.key});

  final FinanceSummary summary;

  @override
  State<MilestoneForm> createState() => _MilestoneFormState();
}

class _MilestoneFormState extends State<MilestoneForm> {
  MilestoneGoal _goal = MilestoneGoal.assets;
  final _value = TextEditingController();
  final _name = TextEditingController();
  String? _problem;
  bool _saving = false;

  @override
  void dispose() {
    _value.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final custom = _goal == MilestoneGoal.custom;
    final milestone = Milestone(
      FinanceItem.newId(),
      goal: _goal,
      target: custom ? 0 : typedAmount(_value) ?? 0,
      name: custom ? _name.text.trim() : '',
      position: FinanceService.lastPosition(widget.summary.milestones),
    );
    final problem = custom
        ? (milestone.name.isEmpty ? 'Enter a name'.i18n : null)
        : milestone.target <= 0
        ? 'Enter a goal'.i18n
        : (widget.summary.progressOf(milestone) ?? 0) >= milestone.target
        ? 'You are already there. Aim a little higher.'.i18n
        : null;
    if (problem != null || _saving) return setState(() => _problem = problem);
    setState(() => _saving = true);
    final saved = await tryFinance(
      context,
      () => FinanceService.save([milestone]),
    );
    if (!mounted) return;
    saved ? Navigator.pop(context, true) : setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final custom = _goal == MilestoneGoal.custom;
    return FinanceSheet(
      title: 'New milestone'.i18n,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (goal, label) in [
              (MilestoneGoal.assets, 'Total assets'.i18n),
              (MilestoneGoal.reserve, 'Emergency fund'.i18n),
              (MilestoneGoal.dividends, 'Dividends'.i18n),
              (MilestoneGoal.custom, 'Custom'.i18n),
            ])
              PillButton(
                label: label,
                selected: goal == _goal,
                onTap: () => setState(() {
                  _goal = goal;
                  _problem = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          switch (_goal) {
            MilestoneGoal.assets => 'Reached when everything you own adds up to this amount.'.i18n,
            MilestoneGoal.reserve => 'Reached when the emergency fund lasts this many months.'.i18n,
            MilestoneGoal.dividends => 'Reached when the dividends of one year add up to this amount.'.i18n,
            MilestoneGoal.custom => 'Not about amounts. You tick it off yourself.'.i18n,
          },
          style: TextStyle(color: AstraColors.of(context).muted),
        ),
        const SizedBox(height: 14),
        if (custom)
          SheetField(
            key: const ValueKey('name'),
            controller: _name,
            label: 'Name'.i18n,
            hint: 'For example: Student loan paid off'.i18n,
            number: false,
          )
        else
          SheetField(
            key: const ValueKey('value'),
            controller: _value,
            label: _goal == MilestoneGoal.reserve
                ? 'Target months'.i18n
                : 'Target amount'.i18n,
          ),
        if (_problem != null)
          Text(
            _problem!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        SheetButton(label: 'Save'.i18n, onTap: _saving ? null : _save),
      ],
    );
  }
}

bool _celebrating = false;

/// Shows the milestones that were reached since the last time, one by one.
Future<void> celebrate(BuildContext context, FinanceSummary summary) async {
  if (_celebrating) return;
  _celebrating = true;
  try {
    for (final milestone in summary.milestones) {
      if (milestone.reachedOn == null || milestone.celebrated) continue;
      if (!context.mounted) return;
      await Navigator.of(context, rootNavigator: true).push<void>(
        PageRouteBuilder(
          pageBuilder: (_, __, ___) =>
              CelebrationPage(summary: summary, milestone: milestone),
          transitionsBuilder: (_, animation, __, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
      milestone.celebrated = true;
      await FinanceService.save([milestone]);
    }
  } finally {
    _celebrating = false;
  }
}

class CelebrationPage extends StatelessWidget {
  const CelebrationPage({
    super.key,
    required this.summary,
    required this.milestone,
  });

  final FinanceSummary summary;
  final Milestone milestone;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final value = summary.progressOf(milestone);
    final next =
        summary.milestones
            .where(
              (m) => m.reachedOn == null && m.goal != MilestoneGoal.custom,
            )
            .toList()
          ..sort(
            (a, b) => milestonePercent(
              summary,
              b,
            ).compareTo(milestonePercent(summary, a)),
          );
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: colors.hero,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 56),
              child: DefaultTextStyle.merge(
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: colors.onHero),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: still ? 1 : .4, end: 1),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.elasticOut,
                      builder: (_, scale, child) =>
                          Transform.scale(scale: scale, child: child),
                      child: StickerImage(
                        asset: StickerCatalog.assetFor('bonus'),
                        size: 168,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      DateFormat.yMMMMd(
                        resolveDateFormatLocaleTag(
                          Localizations.localeOf(context).toString(),
                        ),
                      ).format(milestone.reachedOn ?? summary.today),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      milestoneName(milestone),
                      style: const TextStyle(
                        fontSize: 30,
                        height: 1.3,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      value == null
                          ? 'You made it. Congratulations!'.i18n
                          : 'Now at %s. Congratulations!'.i18n.fill([
                              _milestoneAmount(milestone, value),
                            ]),
                    ),
                    if (next.isNotEmpty) ...[
                      const SizedBox(height: 30),
                      Text(
                        'Next: %s'.i18n.fill([milestoneName(next.first)]),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: milestonePercent(summary, next.first) / 100,
                          minHeight: 9,
                          color: colors.heroFill,
                          backgroundColor: colors.heroSoft,
                        ),
                      ),
                    ],
                    const SizedBox(height: 34),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(200, 52),
                        backgroundColor: colors.heroFill,
                        foregroundColor: colors.hero,
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text('Done'.i18n),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Other assets

class AssetForm extends StatefulWidget {
  const AssetForm(this.summary, {super.key, this.asset});

  final FinanceSummary summary;
  final OtherAsset? asset;

  @override
  State<AssetForm> createState() => _AssetFormState();
}

class _AssetFormState extends State<AssetForm> {
  late final _name = TextEditingController(text: widget.asset?.name);
  late final _value = TextEditingController(
    text: amountText(widget.asset?.value),
  );

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _apply(Future<void> Function() action) async {
    final done = await tryFinance(context, action);
    if (done && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    final value = typedAmount(_value);
    final asset = widget.asset;
    return FinanceSheet(
      title: asset?.name ?? 'Other asset'.i18n,
      text: 'For example a deposit abroad or a policy. Update the value whenever you like.'.i18n,
      children: [
        SheetField(
          controller: _name,
          label: 'Name'.i18n,
          number: false,
          onChanged: (_) => setState(() {}),
        ),
        SheetField(
          controller: _value,
          label: 'Value now'.i18n,
          onChanged: (_) => setState(() {}),
        ),
        SheetButton(
          label: 'Save'.i18n,
          onTap: name.isEmpty || value == null
              ? null
              : () => _apply(
                  () => FinanceService.save([
                    OtherAsset(
                      asset?.id ?? FinanceItem.newId(),
                      name: name,
                      value: value,
                      updatedOn: widget.summary.today,
                      position:
                          asset?.position ??
                          FinanceService.lastPosition(
                            widget.summary.otherAssets,
                          ),
                    ),
                  ]),
                ),
        ),
        if (asset != null) ...[
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => _apply(() => FinanceService.delete(asset)),
            child: Text(
              'Delete'.i18n,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ],
    );
  }
}
