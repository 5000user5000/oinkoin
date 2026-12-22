import 'package:flutter/material.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/records-export.dart';

import '../controllers/tab_records_controller.dart';
import 'period-panel.dart';
import 'styled_action_buttons.dart';

class TabRecordsSearchAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  final TabRecordsController controller;
  final VoidCallback onBackPressed;
  final VoidCallback onDatePickerPressed;
  final VoidCallback onStatisticsPressed;
  final Future<void> Function(RecordsExport) onExport;
  final VoidCallback onFilterPressed;
  final bool hasActiveFilters; // Add this property

  const TabRecordsSearchAppBar({
    Key? key,
    required this.controller,
    required this.onBackPressed,
    required this.onDatePickerPressed,
    required this.onStatisticsPressed,
    required this.onExport,
    required this.onFilterPressed,
    this.hasActiveFilters = false, // Default to false
  }) : super(key: key);

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight * 2);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      centerTitle: false,
      leading: _buildBackButton(context),
      title: PeriodTitle(label: controller.header, onTap: onDatePickerPressed),
      actions: _buildActions(context),
      bottom: _buildSearchTextField(context),
    );
  }

  Widget _buildBackButton(BuildContext context) {
    return StyledActionButton(
      foreground: Theme.of(context).colorScheme.onSurface,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      icon: Icons.arrow_back,
      onPressed: onBackPressed,
      scaleFactor: 1.0,
    );
  }

  List<Widget> _buildActions(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    const double actionButtonScale = 1.0;

    return <Widget>[
      StyledActionButton(
        icon: Icons.calendar_today,
        onPressed: onDatePickerPressed,
        semanticsId: 'select-date',
        tooltip: 'Date Range'.i18n,
        scaleFactor: actionButtonScale,
        foreground: ink,
      ),
      StyledActionButton(
        icon: Icons.donut_small,
        onPressed: onStatisticsPressed,
        semanticsId: 'statistics',
        tooltip: 'Statistics'.i18n,
        scaleFactor: actionButtonScale,
        foreground: ink,
      ),
      ExportMenuButton(onSelected: onExport),
    ];
  }

  PreferredSize _buildSearchTextField(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const double scaleFactor = 1.0;

    final double baseIconSize = 24.0 * scaleFactor;
    final double fontSize = 18.0 * scaleFactor;
    final double iconContainerSize = 48.0 * scaleFactor;
    final double horizontalPadding = 16.0 * scaleFactor;
    final double verticalPadding = 14.0 * scaleFactor;
    final double cursorWidth = 2.0 * scaleFactor;
    final double cursorHeight = 20.0 * scaleFactor;
    final double spacing = 8.0 * scaleFactor;
    final double toolbarHeight = kToolbarHeight * scaleFactor;

    return PreferredSize(
      preferredSize: Size.fromHeight(toolbarHeight),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: spacing),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: controller.searchController,
                cursorColor: colors.onSurface,
                cursorWidth: cursorWidth,
                cursorHeight: cursorHeight,
                decoration: InputDecoration(
                  hintText: 'Search records...'.i18n,
                  hintStyle: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: fontSize,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: colors.onSurface,
                    size: baseIconSize,
                  ),
                  prefixIconConstraints: BoxConstraints(
                    minWidth: iconContainerSize,
                    minHeight: iconContainerSize,
                  ),
                  suffixIcon: controller.searchController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Cancel'.i18n,
                          icon: Icon(
                            Icons.clear,
                            color: colors.onSurface,
                            size: baseIconSize,
                          ),
                          onPressed: () {
                            controller.searchController.clear();
                          },
                          constraints: BoxConstraints(
                            minWidth: iconContainerSize,
                            minHeight: iconContainerSize,
                          ),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: verticalPadding,
                  ),
                  isDense: true,
                ),
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: fontSize,
                  height: 1.2,
                ),
                textAlignVertical: TextAlignVertical.center,
              ),
            ),
            SizedBox(width: spacing),
            _buildFilterButton(scaleFactor, context),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterButton(double scaleFactor, BuildContext context) {
    final filterButton = StyledActionButton(
      icon: Icons.filter_list,
      onPressed: onFilterPressed,
      tooltip: 'Filter records'.i18n,
      foreground: Theme.of(context).colorScheme.onSurface,
      scaleFactor: scaleFactor,
    );

    if (!hasActiveFilters) {
      return filterButton;
    }

    // Wrap with badge when filters are active
    return Stack(
      clipBehavior: Clip.none,
      children: [
        filterButton,
        Positioned(
          right: 8,
          top: 8,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.error,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).colorScheme.surface,
                width: 1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
