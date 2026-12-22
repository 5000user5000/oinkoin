import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/theme/astra-colors.dart';

final _logger = Logger.withContext('Finance');

/// Colors of what the deposits are for. Always the same, whatever is shown.
extension PurposeColors on AstraColors {
  Color get budgetColor => chart[5];
  Color get savingsColor => chart[4];
  Color get fundsColor => chart[3];
  Color get reserveColor => chart[2];
}

/// [value] as an amount, or dots while amounts are hidden.
String shownMoney(double value) =>
    ServiceConfig.privacyModeHiddenNotifier.value
    ? obscuredAmountText
    : formatDefaultCurrencyAmount(value);

/// Like [shownMoney], with a plus sign for gains.
String signedMoney(double value) =>
    '${value > 0 && !ServiceConfig.privacyModeHiddenNotifier.value ? '+' : ''}'
    '${shownMoney(value)}';

String _locale(BuildContext context) =>
    resolveDateFormatLocaleTag(Localizations.localeOf(context).toString());

String shownDay(BuildContext context, DateTime day) =>
    (day.year == DateTime.now().year
            ? DateFormat.MMMd(_locale(context))
            : DateFormat.yMMMd(_locale(context)))
        .format(day);

/// The month [months] from now.
String shownMonth(BuildContext context, int months) {
  final now = DateTime.now();
  return DateFormat.yMMM(
    _locale(context),
  ).format(DateTime(now.year, now.month + months));
}

String shownShares(double shares) => NumberFormat('#,##0.####').format(shares);

String fundName(Fund fund) =>
    fund.isReserve ? 'Emergency fund'.i18n : fund.name;

/// The picture that suits a name typed by the user.
String stickerForName(String name, String fallback) =>
    StickerCatalog.suggestionsFor(name).firstOrNull ?? fallback;

/// Runs [action] and reports a failure; false when it failed.
Future<bool> tryFinance(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } catch (e, st) {
    _logger.handle(e, st, 'Could not change the finance data');
    if (context.mounted) say(context, 'Something went wrong'.i18n);
    return false;
  }
}

void say(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

Future<bool> confirmDelete(BuildContext context, String title, String text) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'.i18n),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Delete'.i18n,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    ).then((value) => value ?? false);

/// A bottom sheet with a title, used by every finance form.
Future<T?> showFinanceSheet<T>(BuildContext context, Widget sheet) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => sheet,
    );

class FinanceSheet extends StatelessWidget {
  const FinanceSheet({
    super.key,
    required this.title,
    this.text,
    required this.children,
  });

  final String title;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        if (text != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              text!,
              style: TextStyle(color: AstraColors.of(context).muted),
            ),
          ),
        const SizedBox(height: 14),
        ...children,
      ],
    ),
  );
}

/// Full-width main action of a sheet.
class SheetButton extends StatelessWidget {
  const SheetButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: onTap,
      child: Text(label, textAlign: TextAlign.center),
    ),
  );
}

class SheetField extends StatelessWidget {
  const SheetField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.number = true,
    this.maxLength,
    this.autofocus = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool number;
  final int? maxLength;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      autofocus: autofocus,
      maxLength: maxLength ?? (number ? 16 : 30),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );
}

/// The typed amount, or null when it is missing, invalid or negative.
double? typedAmount(TextEditingController field) {
  final value = tryParseCurrencyString(field.text.trim());
  return value == null || !value.isFinite || value < 0 ? null : value;
}

String amountText(double? value) =>
    value == null || value == 0 ? '' : getCurrencyValueString(value);

/// Label on the left, value on the right.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: AstraColors.of(context).muted),
          ),
        ),
        const SizedBox(width: 12),
        AtEnd(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The right side of a row: as wide as it needs, but with large text it wraps
/// instead of pushing the left side away.
class AtEnd extends StatelessWidget {
  const AtEnd({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * .42,
    ),
    child: child,
  );
}

/// The highlighted card on top of a finance page.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.label,
    required this.amount,
    this.note,
    this.action,
    this.onTap,
  });

  final String label;
  final String amount;
  final String? note;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return Material(
      color: colors.hero,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 14.5, color: colors.onHero),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amount,
                    style: const TextStyle(
                      fontSize: 40,
                      height: 1.25,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (note != null) Text(note!),
                if (action != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          action!,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: colors.onHero,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Title of a card with an optional link on the right.
class CardTitle extends StatelessWidget {
  const CardTitle(this.title, {super.key, this.action, this.onTap});

  final String title;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      if (action != null)
        AtEnd(
          child: TextButton(
            onPressed: onTap,
            child: Text(action!, textAlign: TextAlign.end),
          ),
        )
      else
        const SizedBox(height: 40),
    ],
  );
}

/// Parts of a whole as one bar. The rows below it name the colors.
class ShareBar extends StatelessWidget {
  const ShareBar(this.parts, {super.key});

  final List<(Color, double)> parts;

  @override
  Widget build(BuildContext context) {
    final shown = parts.where((part) => part.$2 > 0).toList();
    final total = shown.fold(0.0, (sum, part) => sum + part.$2);
    final hidden = ServiceConfig.privacyModeHiddenNotifier.value;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          height: 14,
          child: total <= 0 || hidden
              ? ColoredBox(
                  color: AstraColors.of(context).track,
                  child: const SizedBox.expand(),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, (color, value)) in shown.indexed) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        // At least a sliver, so that a small part is visible.
                        flex: math.max(12, (value / total * 1000).round()),
                        child: ColoredBox(color: color),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// One line of money: what it is, how much, and where to go from it.
class MoneyRow extends StatelessWidget {
  const MoneyRow({
    super.key,
    this.color,
    this.sticker,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    required this.amount,
    this.note,
    this.noteColor,
    this.progress,
    this.trailing,
    this.onTap,
  });

  final Color? color;
  final String? sticker;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final String amount;
  final String? note;
  final Color? noteColor;

  /// 0 to 1; draws a bar below the row.
  final double? progress;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            if (color != null) ...[
              Container(
                width: 9,
                height: 32,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 10),
            ],
            if (sticker != null) ...[
              StickerImage(asset: StickerCatalog.assetFor(sticker!), size: 38),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AtEnd(
                        child: Text(
                          amount,
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (progress != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress!.clamp(0, 1),
                          minHeight: 7,
                          color: colors.accent,
                          backgroundColor: colors.track,
                        ),
                      ),
                    ),
                  if (subtitle != null || note != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            subtitle ?? '',
                            style: TextStyle(
                              fontSize: 13,
                              color: subtitleColor ?? colors.muted,
                            ),
                          ),
                        ),
                        if (note != null) ...[
                          const SizedBox(width: 8),
                          AtEnd(
                            child: Text(
                              note!,
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 13,
                                color: noteColor ?? colors.muted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (onTap != null)
              Icon(Icons.chevron_right, size: 20, color: colors.muted),
          ],
        ),
      ),
    );
  }
}

/// Amount with a slider and round-step buttons, like the monthly budget.
class AmountSlider extends StatelessWidget {
  const AmountSlider({
    super.key,
    required this.label,
    this.color,
    required this.value,
    required this.max,
    required this.step,
    required this.onChanged,
    this.hint,
    this.shown,
  });

  final String label;
  final Color? color;
  final double value;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final String? hint;

  /// Replaces the amount, for values that are not money.
  final String? shown;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    Widget button(IconData icon, String tooltip, double next) => IconButton(
      icon: Icon(icon, size: 20),
      tooltip: '$tooltip: $label',
      visualDensity: VisualDensity.compact,
      onPressed: next == value ? null : () => onChanged(next),
    );
    // From an amount between two steps, go to the nearest one.
    final down = math.max(0.0, ((value / step).ceil() - 1) * step);
    final up = ((value / step).floor() + 1) * step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (color != null) ...[
              CircleAvatar(radius: 5, backgroundColor: color),
              const SizedBox(width: 8),
            ],
            Expanded(
              flex: 4,
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            button(Icons.remove, 'Less'.i18n, down),
            Expanded(
              flex: 5,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  shown ?? formatDefaultCurrencyAmount(value),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            button(Icons.add, 'More'.i18n, up),
          ],
        ),
        Semantics(
          label: label,
          child: Slider(
            value: value.clamp(0, max),
            max: max,
            divisions: (max / step).round(),
            onChanged: onChanged,
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              hint!,
              style: TextStyle(fontSize: 13, color: colors.muted),
            ),
          ),
      ],
    );
  }
}

/// Rows of a card separated by thin lines.
class Rows extends StatelessWidget {
  const Rows(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, child) in children.indexed) ...[
        if (i > 0) const Divider(height: 1),
        child,
      ],
    ],
  );
}

/// Card with the padding used on the finance pages.
class FinanceCard extends StatelessWidget {
  const FinanceCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: AstraCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
