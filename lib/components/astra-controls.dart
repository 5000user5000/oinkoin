import 'package:flutter/material.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// Pill-shaped single choice, used for type, range and frequency switches.
class SegmentedPill<T> extends StatelessWidget {
  const SegmentedPill({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.track,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          for (final MapEntry(:key, :value) in options.entries)
            Expanded(
              child: Semantics(
                selected: key == selected,
                inMutuallyExclusiveGroup: true,
                child: Material(
                  color: key == selected ? colors.onTrack : Colors.transparent,
                  borderRadius: BorderRadius.circular(13),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelected(key),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        value,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.5,
                          color: colors.ink,
                          fontWeight: key == selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded choice or action. [selected] is null for plain actions.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.selected,
    this.leading,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool? selected;
  final Widget? leading;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final on = selected ?? false;
    return Semantics(
      selected: selected,
      child: Material(
        color: on || filled ? colors.accentSoft : colors.card,
        shape: StadiumBorder(
          side: BorderSide(
            color: on
                ? colors.accent
                : filled
                ? Colors.transparent
                : colors.border,
            width: on ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.fromLTRB(leading == null ? 16 : 8, 0, 16, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 6)],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: colors.ink,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// White (or dark) rounded panel that groups related rows.
class AstraCard extends StatelessWidget {
  const AstraCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? AstraColors.of(context).card,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// Buttons fixed to the bottom edge of a full-screen form.
class BottomActions extends StatelessWidget {
  const BottomActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: SizedBox(height: 52, child: child)),
          ],
        ],
      ),
    ),
  );
}

/// Titled panel of settings rows, separated by thin lines.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              title!,
              style: TextStyle(
                fontSize: 13.5,
                color: AstraColors.of(context).muted,
              ),
            ),
          ),
        AstraCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                child,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
