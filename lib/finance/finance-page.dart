import 'package:flutter/material.dart';
import 'package:piggybank/budgets/budgets-page.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/floating-bar/floating-bar-body.dart';
import 'package:piggybank/components/page-actions.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-summary.dart';
import 'package:piggybank/finance/finance-widgets.dart';
import 'package:piggybank/finance/fund-sheets.dart';
import 'package:piggybank/finance/goal-sheets.dart';
import 'package:piggybank/finance/plan-page.dart';
import 'package:piggybank/finance/stocks-page.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/records/add-record-page.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

enum FinanceSection { savings, goals, assets }

/// Savings by purpose, wishes and milestones, and everything the user owns.
class FinancePage extends StatefulWidget {
  const FinancePage({super.key, this.load = FinanceService.load});

  /// Replaced in tests.
  final Future<FinanceSummary> Function() load;

  @override
  State<FinancePage> createState() => FinancePageState();
}

class FinancePageState extends State<FinancePage> {
  static final _logger = Logger.withContext('FinancePage');

  FinanceSection _section = FinanceSection.savings;
  FinanceSummary? _summary;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// Lets the tutorial open one part directly.
  void show(FinanceSection section) => setState(() => _section = section);

  Future<void> reload() async {
    final request = ++_request;
    try {
      final summary = await widget.load();
      if (!mounted || request != _request) return;
      setState(() {
        _failed = false;
        _summary = summary;
      });
      await celebrate(context, summary);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not load the finance page');
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  /// Opens a sheet or page and refreshes when it changed something.
  Future<void> _open(Future<Object?> Function() open) async {
    final changed = await open();
    if (mounted && changed != null && changed != false) await reload();
  }

  Future<void> _push(Widget page) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) await reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: false,
      automaticallyImplyLeading: false,
      title: Text('Finance'.i18n),
      actions: [
        const PrivacyButton(),
        SettingsButton(onClosed: reload),
        const SizedBox(width: 4),
      ],
    ),
    body: ValueListenableBuilder<bool>(
      valueListenable: ServiceConfig.privacyModeHiddenNotifier,
      builder: (context, _, __) {
        final summary = _summary;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            SegmentedPill<FinanceSection>(
              options: {
                FinanceSection.savings: 'Deposits'.i18n,
                FinanceSection.goals: 'Goals'.i18n,
                FinanceSection.assets: 'Assets'.i18n,
              },
              selected: _section,
              onSelected: (section) => setState(() => _section = section),
            ),
            const SizedBox(height: 14),
            if (_failed)
              Padding(
                padding: const EdgeInsets.all(48),
                child: Center(child: Text('Something went wrong'.i18n)),
              )
            else if (summary == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ...switch (_section) {
                FinanceSection.savings => _savings(summary),
                FinanceSection.goals => _goals(summary),
                FinanceSection.assets => _assets(summary),
              },
            const BottomBarSpacer(extra: 0),
          ],
        );
      },
    ),
  );

  // Savings

  List<Widget> _savings(FinanceSummary s) {
    final colors = AstraColors.of(context);
    final account = s.account;
    final plan = FinanceCard(
      children: [
        CardTitle(
          'Monthly plan'.i18n,
          action: s.monthlyIncome > 0 ? 'Adjust'.i18n : 'Start'.i18n,
          onTap: () => _push(const PlanPage()),
        ),
        if (s.monthlyIncome <= 0)
          Text(
            'Decide how much of each salary goes to the budget, savings and funds.'.i18n,
            style: TextStyle(color: colors.muted),
          )
        else ...[
          ShareBar(planParts(s, colors)),
          const SizedBox(height: 8),
          Text(
            s.intoSavings >= 0
                ? '%s a month goes to savings'.i18n.fill([
                    shownMoney(s.intoSavings),
                  ])
                : '%s more than the income'.i18n.fill([
                    shownMoney(-s.intoSavings),
                  ]),
            style: TextStyle(
              color: s.intoSavings < 0
                  ? Theme.of(context).colorScheme.error
                  : colors.muted,
            ),
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
    final budgets = FinanceCard(
      children: [
        MoneyRow(
          sticker: 'chart',
          title: 'Budgets by category'.i18n,
          subtitle: 'Limits for single categories or tags'.i18n,
          amount: '',
          onTap: () => _push(const BudgetsPage()),
        ),
      ],
    );
    if (account == null || !s.isTracking) {
      return [
        HeroCard(
          label: 'Deposits'.i18n,
          amount: 'How much do you have now?'.i18n,
          note: 'Enter it once. Your entries add to it and take from it from then on.'.i18n,
          action: 'Enter my savings'.i18n,
          onTap: () => _open(
            () => showFinanceSheet<bool>(context, CashSheet(summary: s)),
          ),
        ),
        plan,
        if (ServiceConfig.budgetsEnabled) budgets,
      ];
    }
    final months = s.reserveMonths;
    return [
      HeroCard(
        label: 'Deposits'.i18n,
        amount: shownMoney(s.cash),
        note: 'Follows your entries'.i18n,
        action: 'Checked on %s'.i18n.fill([
          shownDay(context, account.checkedOn),
        ]),
        onTap: () => _open(
          () => showFinanceSheet<bool>(context, CashSheet(summary: s)),
        ),
      ),
      FinanceCard(
        children: [
          CardTitle(
            'What the money is for'.i18n,
            action: 'How it is split'.i18n,
            onTap: () => showFinanceSheet<void>(context, SplitSheet(summary: s)),
          ),
          ShareBar([
            if (s.budgetTarget > 0) (colors.budgetColor, s.spendable),
            (colors.savingsColor, s.savings),
            (colors.fundsColor, s.inFunds),
            (colors.reserveColor, s.reserveBalance),
          ]),
          const SizedBox(height: 6),
          Rows([
            if (s.budgetTarget > 0)
              MoneyRow(
                color: colors.budgetColor,
                title: 'Left to spend this month'.i18n,
                subtitle: s.budgetLeft < 0
                    ? '%s over, paid from savings'.i18n.fill([
                        shownMoney(-s.budgetLeft),
                      ])
                    : null,
                amount: shownMoney(s.spendable),
                onTap: () => _push(const PlanPage()),
              ),
            if (s.upcoming > 0)
              MoneyRow(
                color: colors.track,
                title: 'Entered for later this month'.i18n,
                amount: shownMoney(s.upcoming),
              ),
            MoneyRow(
              color: colors.savingsColor,
              title: 'General savings'.i18n,
              subtitle: s.savings < 0
                  ? 'More is set aside than there is'.i18n
                  : 'Use it whenever you like'.i18n,
              subtitleColor: s.savings < 0
                  ? Theme.of(context).colorScheme.error
                  : null,
              amount: shownMoney(s.savings),
              onTap: () => _open(
                () => showFinanceSheet<bool>(context, SavingsSheet(summary: s)),
              ),
            ),
            for (final status in s.funds)
              MoneyRow(
                color: colors.fundsColor,
                title: status.fund.name,
                subtitle: fundNote(status),
                amount: shownMoney(status.balance),
                onTap: () => _open(() => openFund(context, s, status)),
              ),
            MoneyRow(
              color: colors.reserveColor,
              title: 'Emergency fund'.i18n,
              subtitle: s.reserveBalance <= 0
                  ? 'Nothing set aside yet'.i18n
                  : months == null
                  ? 'Keep it for emergencies'.i18n
                  : 'Keep it untouched. Covers %s months'.i18n.fill([
                      months.toStringAsFixed(1),
                    ]),
              amount: shownMoney(s.reserveBalance),
              onTap: () => _open(() => openReserve(context, s)),
            ),
          ]),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: Text('New fund'.i18n),
              onPressed: () =>
                  _open(() => showFinanceSheet<Fund>(context, FundForm(s))),
            ),
          ),
        ],
      ),
      plan,
      if (ServiceConfig.budgetsEnabled) budgets,
    ];
  }

  // Goals

  List<Widget> _goals(FinanceSummary s) {
    final wishes = s.wishes;
    final open = s.milestones.where((m) => m.reachedOn == null).toList();
    final reached = s.milestones.where((m) => m.reachedOn != null).toList()
      ..sort((a, b) => b.reachedOn!.compareTo(a.reachedOn!));
    return [
      FinanceCard(
        children: [
          CardTitle(
            'Wish list'.i18n,
            action: 'New wish'.i18n,
            onTap: () => _open(
              () => showFinanceSheet<bool>(context, WishForm(s)),
            ),
          ),
          if (wishes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Add what you would like to buy and see when you can afford it.'.i18n,
                style: TextStyle(color: AstraColors.of(context).muted),
              ),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: wishes.length,
              onReorderItem: (from, to) => _reorder(s, from, to),
              itemBuilder: (context, i) => MoneyRow(
                key: ValueKey(wishes[i].wish.id),
                sticker: wishes[i].wish.sticker,
                title: wishes[i].wish.name,
                amount: shownMoney(wishes[i].wish.price),
                progress: ServiceConfig.privacyModeHiddenNotifier.value
                    ? 0
                    : wishes[i].progress,
                subtitle: wishNote(context, wishes[i]),
                onTap: () => _openWish(s, wishes[i]),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: Tooltip(
                    message: 'Drag to change the order'.i18n,
                    child: const SizedBox.square(
                      dimension: 44,
                      child: Icon(Icons.drag_handle, size: 22),
                    ),
                  ),
                ),
              ),
            ),
          if (wishes.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Wishes at the top are paid for first.'.i18n,
                style: TextStyle(
                  fontSize: 13,
                  color: AstraColors.of(context).muted,
                ),
              ),
            ),
          if (s.boughtWishes.isNotEmpty)
            MoneyRow(
              title: 'Bought: %s'.i18n.fill(['${s.boughtWishes.length}']),
              amount: '',
              onTap: () => _open(
                () => showFinanceSheet<bool>(context, BoughtSheet(s)),
              ),
            ),
        ],
      ),
      FinanceCard(
        children: [
          CardTitle(
            'Milestones'.i18n,
            action: 'New milestone'.i18n,
            onTap: () => _open(
              () => showFinanceSheet<bool>(context, MilestoneForm(s)),
            ),
          ),
          if (s.milestones.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Set one and the app tells you when you get there.'.i18n,
                style: TextStyle(color: AstraColors.of(context).muted),
              ),
            ),
          Rows([
            for (final milestone in open)
              MoneyRow(
                title: milestoneName(milestone),
                amount: milestone.goal == MilestoneGoal.custom
                    ? 'Not yet'.i18n
                    : '${milestonePercent(s, milestone)}%',
                progress: milestone.goal == MilestoneGoal.custom
                    ? null
                    : milestonePercent(s, milestone) / 100,
                onTap: () => _open(
                  () => showFinanceSheet<bool>(
                    context,
                    MilestoneSheet(summary: s, milestone: milestone),
                  ),
                ),
              ),
            for (final milestone in reached)
              MoneyRow(
                sticker: 'bonus',
                title: milestoneName(milestone),
                subtitle: 'Reached on %s'.i18n.fill([
                  shownDay(context, milestone.reachedOn!),
                ]),
                amount: '',
                onTap: () => _open(
                  () => showFinanceSheet<bool>(
                    context,
                    MilestoneSheet(summary: s, milestone: milestone),
                  ),
                ),
              ),
          ]),
        ],
      ),
    ];
  }

  Future<void> _reorder(FinanceSummary s, int from, int to) async {
    final ordered = [for (final status in s.wishes) status.wish];
    ordered.insert(to, ordered.removeAt(from));
    await tryFinance(context, () => FinanceService.reorderWishes(ordered));
    if (mounted) await reload();
  }

  Future<void> _openWish(FinanceSummary s, WishStatus status) async {
    final result = await showFinanceSheet<WishAction>(
      context,
      WishSheet(summary: s, status: status),
    );
    if (!mounted || result == null) return;
    switch (result) {
      case WishAction.changed:
        await reload();
      case WishAction.edit:
        await _open(
          () => showFinanceSheet<bool>(context, WishForm(s, wish: status.wish)),
        );
      case WishAction.buy:
        final wish = status.wish;
        final saved = await Navigator.of(context, rootNavigator: true)
            .push<bool>(
              MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => AddRecordPage(
                  initialAmount: wish.price,
                  initialTitle: wish.name,
                  initialAllocation: status.payer == null
                      ? Allocation.savings
                      : Allocation.fund(status.payer!.id),
                ),
              ),
            );
        if (!mounted) return;
        if (saved ?? false) {
          wish.boughtOn = s.today;
          await tryFinance(context, () => FinanceService.save([wish]));
        }
        if (mounted) await reload();
    }
  }

  // Assets

  List<Widget> _assets(FinanceSummary s) {
    final colors = AstraColors.of(context);
    final p = s.portfolio;
    final months = s.monthsCovered;
    return [
      HeroCard(
        label: 'Total assets'.i18n,
        amount: shownMoney(s.totalAssets),
        note: months == null
            ? null
            : 'Enough for %s without any income'.i18n.fill([
                shownDuration(months),
              ]),
      ),
      FinanceCard(
        children: [
          CardTitle('Where it is'.i18n),
          ShareBar([
            (colors.savingsColor, s.cash),
            (colors.chart[0], p.etfValue),
            (colors.chart[1], p.stockValue),
            (
              colors.chartOther,
              s.otherAssets.fold(0.0, (sum, asset) => sum + asset.value),
            ),
          ]),
          const SizedBox(height: 6),
          Rows([
            MoneyRow(
              color: colors.savingsColor,
              title: 'Deposits'.i18n,
              subtitle: !s.isTracking ? 'Not entered yet'.i18n : null,
              amount: shownMoney(s.cash),
              onTap: () => setState(() => _section = FinanceSection.savings),
            ),
            if (p.etfValue > 0)
              MoneyRow(
                color: colors.chart[0],
                title: 'ETFs'.i18n,
                amount: shownMoney(p.etfValue),
                onTap: () => _push(const StocksPage()),
              ),
            if (p.stockValue > 0)
              MoneyRow(
                color: colors.chart[1],
                title: 'Stocks'.i18n,
                amount: shownMoney(p.stockValue),
                onTap: () => _push(const StocksPage()),
              ),
            for (final asset in s.otherAssets)
              MoneyRow(
                color: colors.chartOther,
                title: asset.name,
                subtitle: 'Updated by hand, %s'.i18n.fill([
                  shownDay(context, asset.updatedOn),
                ]),
                amount: shownMoney(asset.value),
                onTap: () => _open(
                  () => showFinanceSheet<bool>(
                    context,
                    AssetForm(s, asset: asset),
                  ),
                ),
              ),
          ]),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: Text('Other asset'.i18n),
              onPressed: () => _open(
                () => showFinanceSheet<bool>(context, AssetForm(s)),
              ),
            ),
          ),
        ],
      ),
      FinanceCard(
        children: [
          CardTitle(
            'Stocks and ETFs'.i18n,
            action: p.trades.isEmpty ? 'Start'.i18n : 'Open'.i18n,
            onTap: () => _push(const StocksPage()),
          ),
          if (p.trades.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Register what you hold to see its value, dividends and results.'.i18n,
                style: TextStyle(color: colors.muted),
              ),
            )
          else ...[
            InfoRow('Market value'.i18n, shownMoney(p.value)),
            InfoRow('Unrealized'.i18n, signedMoney(p.gain)),
            InfoRow(
              'Dividends this year'.i18n,
              shownMoney(p.dividendsIn(s.today.year)),
            ),
          ],
        ],
      ),
    ];
  }
}

/// `2 years 5 months` from a number of months.
String shownDuration(double months) {
  final whole = months.floor();
  final (years, rest) = (whole ~/ 12, whole % 12);
  if (whole > 12 * 100) return 'more than 100 years'.i18n;
  return [
    if (years > 0) '%s years'.i18n.fill(['$years']),
    if (rest > 0 || years == 0) '%s months'.i18n.fill(['$rest']),
  ].join(' ');
}
