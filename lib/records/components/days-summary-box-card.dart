import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:piggybank/helpers/currency_breakdown_sheet.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/i18n.dart';

class DaysSummaryBox extends StatefulWidget {
  /// DaysSummaryBox is a card that, given a list of records,
  /// shows the total income, total expenses, total balance resulting from
  /// all the movements in input days.
  ///
  /// The top row shows [walletLabel] and [walletBalanceString], and is tappable
  /// via [onWalletRowTap] to open the wallet filter picker.

  final List<Record?> records;
  final String? periodLabel;
  final String walletLabel;
  final String walletBalanceString;
  final double? walletBalance;
  final Map<int, String?> walletCurrencyMap;
  final VoidCallback? onWalletRowTap;

  /// When false, the wallet header row (and its divider) is hidden, showing
  /// only the Income / Expenses / Balance stats. Used when the wallets feature
  /// is disabled or the "Show wallet bar on the homepage" toggle is off.
  final bool showWalletRow;

  DaysSummaryBox(
    this.records, {
    this.periodLabel,
    required this.walletLabel,
    required this.walletBalanceString,
    this.walletBalance,
    this.walletCurrencyMap = const {},
    this.onWalletRowTap,
    this.showWalletRow = true,
  });

  @override
  DaysSummaryBoxState createState() => DaysSummaryBoxState();
}

class DaysSummaryBoxState extends State<DaysSummaryBox> {
  final _biggerFont = const TextStyle(
    fontSize: 20.0,
    fontWeight: FontWeight.w700,
  );
  final _subtitleFont = const TextStyle(fontSize: 13.0);
  final _walletRowFont = const TextStyle(fontSize: 15.0);

  /// A transfer seen from a single side (wallet-filtered view) moves money
  /// into or out of the viewed wallet, so it counts toward income/expenses by
  /// its sign instead of being excluded like a fully-visible transfer.
  bool _isSingleSideTransfer(Record? record) =>
      record?.isTransfer == true && record!.isSingleSideTransferView;

  Iterable<Record?> get _incomeRecords => widget.records.where(
    (record) =>
        (record?.category?.categoryType == CategoryType.income &&
            !record!.isTransfer) ||
        (_isSingleSideTransfer(record) && (record!.value ?? 0) > 0),
  );

  Iterable<Record?> get _expenseRecords => widget.records.where(
    (record) =>
        (record?.category?.categoryType == CategoryType.expense &&
            !record!.isTransfer) ||
        (_isSingleSideTransfer(record) && (record!.value ?? 0) < 0),
  );

  Iterable<Record?> get _balanceRecords => widget.records.where(
    (record) =>
        record != null &&
        (!record.isTransfer || record.isSingleSideTransferView),
  );

  Widget _buildAmountWidget(
    Iterable<Record?> records, {
    bool isAbsValue = true,
    Color? color,
    RecordsTotalResult? precomputed,
    double size = 20,
    bool hidden = false,
  }) {
    final style = _biggerFont.copyWith(color: color, fontSize: size);
    if (hidden) {
      // Concealed: no value, no currency breakdown gesture.
      return obscuredAmountTextWidget(style);
    }
    final result =
        precomputed ??
        computeConvertedTotal(
          records,
          widget.walletCurrencyMap,
          isAbsValue: isAbsValue,
        );
    final text = formatRecordsTotalResult(result);
    final textWidget = Text(
      text,
      style: style,
      overflow: TextOverflow.ellipsis,
    );

    if (!hasMixedCurrencies(records, widget.walletCurrencyMap))
      return textWidget;

    return GestureDetector(
      onLongPress: () => showCurrencyBreakdownSheet(
        context,
        records,
        widget.walletCurrencyMap,
        isAbsValue: isAbsValue,
      ),
      child: textWidget,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ServiceConfig.privacyModeHiddenNotifier,
      builder: (context, privacyMode, _) =>
          _buildCard(context, hidden: privacyMode),
    );
  }

  Widget _buildCard(BuildContext context, {required bool hidden}) {
    // Tapping any amount quickly shows or hides all amounts (privacy mode).
    final VoidCallback togglePrivacy = () =>
        ServiceConfig.setPrivacyModeHidden(!hidden);
    final brightness = Theme.of(context).brightness;
    final dimColor = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.6);
    final balanceResult = computeConvertedTotal(
      _balanceRecords,
      widget.walletCurrencyMap,
      isAbsValue: false,
    );
    final income = computeConvertedTotal(
      _incomeRecords,
      widget.walletCurrencyMap,
      isAbsValue: true,
    );
    final expenses = computeConvertedTotal(
      _expenseRecords,
      widget.walletCurrencyMap,
      isAbsValue: true,
    );
    final ink = brightness == Brightness.light
        ? const Color(0xFF624A42)
        : Colors.white;
    const blue = Color(0xFF56B9E9);
    const yellow = Color(0xFFFFCB63);
    Widget stat(
      String label,
      Color? dot,
      Iterable<Record?> rows,
      RecordsTotalResult result,
      double size,
    ) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dot != null) ...[
                  Icon(Icons.circle, size: 10, color: dot),
                  const SizedBox(width: 6),
                ],
                Text(label, style: _subtitleFont.copyWith(color: ink)),
              ],
            ),
            const SizedBox(height: 3),
            _buildAmountWidget(
              rows,
              precomputed: result,
              color: dot == null && result.total < 0 && !hidden
                  ? Theme.of(context).colorScheme.error
                  : ink,
              size: size,
              hidden: hidden,
              isAbsValue: dot != null,
            ),
          ],
        ),
      );
    }

    return Material(
      color: brightness == Brightness.light
          ? Colors.white
          : Theme.of(context).colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Wallet header row
          if (widget.showWalletRow) ...[
            InkWell(
              onTap: widget.onWalletRowTap,
              // Enforce a 48dp minimum touch target even though the visual
              // row is compact, as recommended by the Android guidelines and
              // WCAG 2.5.5 (Target Size).
              child: SizedBox(
                height: 48,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 48.0,
                    minWidth: 48.0,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.walletLabel,
                          style: _walletRowFont,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: hidden
                              ? obscuredAmountTextWidget(_walletRowFont)
                              : Text(
                                  widget.walletBalanceString,
                                  style: widget.walletBalance != null
                                      ? _walletRowFont.copyWith(
                                          color: getAmountColor(
                                            widget.walletBalance!,
                                            brightness,
                                          ),
                                        )
                                      : _walletRowFont,
                                ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right, size: 18, color: dimColor),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
          ],
          if (widget.periodLabel != null)
            SizedBox(
              height: 20,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(widget.periodLabel!, style: _subtitleFont),
              ),
            ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: togglePrivacy,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final height = constraints.maxHeight;
                  final expanded = height >= 128;
                  final diameter = math.min(174.0, height - 12);
                  final expense = stat(
                    "Expenses".i18n,
                    yellow,
                    _expenseRecords,
                    expenses,
                    20,
                  );
                  final earned = stat(
                    "Income".i18n,
                    blue,
                    _incomeRecords,
                    income,
                    20,
                  );
                  final balance = stat(
                    "Net balance".i18n,
                    null,
                    _balanceRecords,
                    balanceResult,
                    expanded ? 29 : 20,
                  );
                  if (!expanded) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        key: const ValueKey("compact-summary"),
                        children: [
                          for (final item in [expense, earned, balance])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: item,
                              ),
                            ),
                        ],
                      ),
                    );
                  }
                  final stacked =
                      constraints.maxWidth < 355 ||
                      MediaQuery.textScalerOf(context).scale(14) > 18 ||
                      (!hidden &&
                          constraints.maxWidth < 440 &&
                          (formatRecordsTotalResult(income).length > 10 ||
                              formatRecordsTotalResult(expenses).length > 10));
                  final ring = SizedBox.square(
                    dimension: stacked ? diameter * .74 : diameter,
                    child: CustomPaint(
                      painter: _FlowRing(
                        hidden ? 0 : income.total.abs(),
                        hidden ? 0 : expenses.total.abs(),
                        blue,
                        yellow,
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(
                          diameter * (stacked ? .12 : .16),
                        ),
                        child: balance,
                      ),
                    ),
                  );
                  if (stacked) {
                    return Column(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(child: expense),
                              Expanded(child: earned),
                            ],
                          ),
                        ),
                        ring,
                        const SizedBox(height: 4),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: expense,
                        ),
                      ),
                      ring,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: earned,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SummaryHeader extends SliverPersistentHeaderDelegate {
  final DaysSummaryBox child;
  final bool showWallet;
  SummaryHeader({required this.child, required this.showWallet});
  double get _extra =>
      (showWallet ? 49.0 : 0.0) + (child.periodLabel == null ? 0 : 20);
  @override
  double get minExtent => 66 + _extra;
  @override
  double get maxExtent => 192 + _extra;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(child: child);
  @override
  bool shouldRebuild(SummaryHeader oldDelegate) => child != oldDelegate.child;
}

class _FlowRing extends CustomPainter {
  final double income, expense;
  final Color blue, yellow, empty;
  _FlowRing(this.income, this.expense, this.blue, this.yellow, this.empty);
  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * .095;
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    if (income == 0 || expense == 0) {
      canvas.drawOval(
        rect,
        paint
          ..color = income > 0
              ? blue
              : expense > 0
              ? yellow
              : empty,
      );
      return;
    }
    const full = math.pi * 2;
    final angle = full * income / (income + expense);
    final gap = math.min(.26, math.min(angle, full - angle) * .35);
    paint.strokeCap = gap >= .25 ? StrokeCap.round : StrokeCap.butt;
    canvas.drawArc(
      rect,
      -math.pi / 2 + gap / 2,
      angle - gap,
      false,
      paint..color = blue,
    );
    canvas.drawArc(
      rect,
      -math.pi / 2 + angle + gap / 2,
      full - angle - gap,
      false,
      paint..color = yellow,
    );
  }

  @override
  bool shouldRepaint(_FlowRing old) =>
      income != old.income || expense != old.expense || empty != old.empty;
}
