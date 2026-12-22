import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/theme/astra-colors.dart';

import 'animated-navigation-icon.dart';
import 'tab-destination.dart';

/// The navigation bar docked at the bottom of the tab roots, with the
/// add-record button raised in the middle.
class ClassicNavigationBar extends StatelessWidget {
  const ClassicNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  /// The tabs, in bar order.
  final List<TabDestination> destinations;

  /// Index of the selected tab in [destinations].
  final int selectedIndex;

  /// Called with the index in [destinations] of the entry that was tapped.
  final ValueChanged<int> onSelected;

  static const double height = 68;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return Material(
      color: colors.card,
      shape: Border(top: BorderSide(color: colors.line)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              for (final (i, destination) in destinations.indexed)
                Expanded(
                  child: destination.isAction
                      ? _action(colors, destination, i)
                      : _tab(context, colors, destination, i),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _select(int index) {
    if (ServiceConfig.navigationBarHapticsEnabledNotifier.value) {
      HapticFeedback.selectionClick();
    }
    onSelected(index);
  }

  Widget _action(AstraColors colors, TabDestination destination, int index) {
    return Center(
      child: Semantics(
        identifier: destination.semanticsIdentifier,
        button: true,
        label: destination.label,
        child: SizedBox.square(
          dimension: 56,
          child: Material(
            color: colors.accent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _select(index),
              child: Icon(destination.icon, color: colors.onAccent, size: 28),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(
    BuildContext context,
    AstraColors colors,
    TabDestination destination,
    int index,
  ) {
    final selected = index == selectedIndex;
    final color = selected ? colors.accent : colors.muted;
    return Semantics(
      identifier: selected
          ? '${destination.semanticsIdentifier}-selected'
          : destination.semanticsIdentifier,
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: () => _select(index),
        radius: 40,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconTheme(
              data: IconThemeData(color: color, size: 24),
              child: AnimatedNavigationIcon(
                key: ValueKey<String>(destination.semanticsIdentifier),
                isSelected: selected,
                icon: destination.icon,
                selectedIcon: destination.selectedIcon,
                motion: destination.motion,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.25),
              style: TextStyle(
                fontSize: 11.5,
                color: color,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
