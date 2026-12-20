import 'package:flutter/material.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/records/components/styled_popup_menu_button.dart';
import 'package:piggybank/services/service-config.dart';

import '../../helpers/records-utility-functions.dart';
import '../controllers/tab_records_controller.dart';
import 'styled_action_buttons.dart';

class TabRecordsAppBar extends StatelessWidget {
  final TabRecordsController controller;
  final bool isAppBarExpanded;
  final bool simplifyAppBar;
  final String profileName;
  final VoidCallback onProfileTapped;
  final VoidCallback onDatePickerPressed;
  final VoidCallback onStatisticsPressed;
  final VoidCallback onSearchPressed;
  final Function(int) onMenuItemSelected;

  // Select-mode props (all optional — only used when isSelectMode is true)
  final bool isSelectMode;
  final int selectedCount;
  final VoidCallback? onClose;
  final VoidCallback? onDelete;
  final VoidCallback? onSelectAll;
  final VoidCallback? onDuplicate;
  final VoidCallback? onMoveToWallet;

  const TabRecordsAppBar({
    Key? key,
    required this.controller,
    required this.isAppBarExpanded,
    this.simplifyAppBar = false,
    required this.profileName,
    required this.onProfileTapped,
    required this.onDatePickerPressed,
    required this.onStatisticsPressed,
    required this.onSearchPressed,
    required this.onMenuItemSelected,
    this.isSelectMode = false,
    this.selectedCount = 0,
    this.onClose,
    this.onDelete,
    this.onSelectAll,
    this.onDuplicate,
    this.onMoveToWallet,
  }) : super(key: key);

  Color? get _ink => simplifyAppBar && !isSelectMode ? null : Colors.white;

  @override
  Widget build(BuildContext context) {
    final headerFontSize = controller.getHeaderFontSize();
    final headerPaddingBottom = controller.getHeaderPaddingBottom();
    final canShiftBack = controller.canShiftBack();
    final canShiftForward = controller.canShiftForward();

    if (simplifyAppBar) {
      return SliverAppBar(
        elevation: 0,
        forceElevated: isSelectMode,
        backgroundColor: isSelectMode
            ? Theme.of(context).primaryColor
            : Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surface
            : const Color(0xFFFFFCF7),
        surfaceTintColor: Colors.transparent,
        foregroundColor: isSelectMode
            ? Colors.white
            : Theme.of(context).colorScheme.onSurface,
        automaticallyImplyLeading: false,
        pinned: true,
        leading: isSelectMode
            ? IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: onClose,
              )
            : (profileName.isNotEmpty ? _buildLeading(context) : null),
        title: isSelectMode
            ? Text(
                "$selectedCount ${"selected".i18n}",
                style: const TextStyle(color: Colors.white),
              )
            : null,
        actions: isSelectMode
            ? _buildSelectionActions()
            : _buildActions(context),
        bottom: isSelectMode
            ? null
            : _buildBottomBar(headerFontSize, canShiftBack, canShiftForward),
      );
    }

    return SliverAppBar(
      elevation: 0,
      forceElevated: isSelectMode,
      backgroundColor: Theme.of(context).primaryColor,
      automaticallyImplyLeading: false,
      pinned: true,
      expandedHeight: MediaQuery.of(context).size.height * 0.20 < 180.0
          ? 180.0
          : MediaQuery.of(context).size.height * 0.20,
      leading: isSelectMode
          ? IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: onClose,
            )
          : (profileName.isNotEmpty && isAppBarExpanded)
          ? _buildLeading(context)
          : null,
      title: isSelectMode
          ? Text(
              "$selectedCount ${"selected".i18n}",
              style: const TextStyle(color: Colors.white),
            )
          : null,
      actions: isSelectMode ? _buildSelectionActions() : _buildActions(context),
      flexibleSpace: FlexibleSpaceBar(
        stretchModes: const <StretchMode>[
          StretchMode.zoomBackground,
          StretchMode.blurBackground,
          StretchMode.fadeTitle,
        ],
        centerTitle: false,
        titlePadding: _getTitlePadding(
          headerPaddingBottom,
          canShiftBack,
          canShiftForward,
        ),
        title: isSelectMode && !isAppBarExpanded
            ? null
            : _buildTitle(headerFontSize, canShiftBack, canShiftForward),
        background: _buildBackground(),
      ),
    );
  }

  /// Bottom row of the simplified app bar: the period text with its shift
  /// arrows, mirroring the search app bar's two-row (toolbar + bottom) shape.
  PreferredSizeWidget _buildBottomBar(
    double headerFontSize,
    bool canShiftBack,
    bool canShiftForward,
  ) {
    return PreferredSize(
      preferredSize: const Size.fromHeight(48),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
        child: _buildTitle(headerFontSize, canShiftBack, canShiftForward),
      ),
    );
  }

  /// Profile button with icon and initials in the AppBar leading slot.
  Widget _buildLeading(BuildContext context) {
    return Row(
      children: [
        StyledActionButton(
          foreground: _ink ?? Theme.of(context).colorScheme.onSurface,
          icon: Icons.person,
          onPressed: onProfileTapped,
          semanticsId: 'profile',
        ),
      ],
    );
  }

  List<Widget> _buildActions(BuildContext context) {
    const double actionButtonScale = 1.0;
    // Eye toggle mirrors the profile button: visible while the bar is
    // expanded (or simplified), hidden once it collapses on scroll.
    final showPrivacyToggle = simplifyAppBar || isAppBarExpanded;

    return <Widget>[
      if (showPrivacyToggle)
        ValueListenableBuilder<bool>(
          valueListenable: ServiceConfig.privacyModeEnabledNotifier,
          builder: (context, armed, _) {
            // Disarmed: no eye button, taps do nothing, amounts stay visible.
            if (!armed) return const SizedBox.shrink();
            return ValueListenableBuilder<bool>(
              valueListenable: ServiceConfig.privacyModeHiddenNotifier,
              builder: (context, hidden, _) => StyledActionButton(
                foreground: _ink ?? Theme.of(context).colorScheme.onSurface,
                icon: hidden ? Icons.visibility_off : Icons.visibility,
                onPressed: () => ServiceConfig.setPrivacyModeHidden(!hidden),
                tooltip: hidden ? "Show amounts".i18n : "Hide amounts".i18n,
                semanticsId: 'privacy-toggle',
                scaleFactor: actionButtonScale,
              ),
            );
          },
        ),
      StyledActionButton(
        foreground: _ink ?? Theme.of(context).colorScheme.onSurface,
        icon: Icons.calendar_today,
        onPressed: onDatePickerPressed,
        semanticsId: 'select-date',
        scaleFactor: actionButtonScale,
      ),
      StyledActionButton(
        foreground: _ink ?? Theme.of(context).colorScheme.onSurface,
        icon: Icons.donut_small,
        onPressed: onStatisticsPressed,
        semanticsId: 'statistics',
        scaleFactor: actionButtonScale,
      ),
      StyledActionButton(
        foreground: _ink ?? Theme.of(context).colorScheme.onSurface,
        icon: Icons.search,
        onPressed: onSearchPressed,
        semanticsId: 'search-button',
        scaleFactor: actionButtonScale,
      ),
      StyledPopupMenuButton(
        foreground: _ink ?? Theme.of(context).colorScheme.onSurface,
        onSelected: onMenuItemSelected,
        scaleFactor: actionButtonScale,
      ),
    ];
  }

  List<Widget> _buildSelectionActions() {
    return [
      IconButton(
        icon: const Icon(Icons.delete_outline, color: Colors.white),
        tooltip: "Delete".i18n,
        onPressed: selectedCount > 0 ? onDelete : null,
      ),
      PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white),
        onSelected: (value) {
          if (value == 'select_all') {
            onSelectAll?.call();
          } else if (value == 'duplicate') {
            onDuplicate?.call();
          } else if (value == 'move_wallet') {
            onMoveToWallet?.call();
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'select_all', child: Text('Select all'.i18n)),
          PopupMenuItem(value: 'duplicate', child: Text('Duplicate'.i18n)),
          if (ServiceConfig.isPremium && ServiceConfig.walletsEnabled)
            PopupMenuItem(
              value: 'move_wallet',
              child: Text('Move to wallet'.i18n),
            ),
        ],
      ),
    ];
  }

  Widget _buildTitle(
    double headerFontSize,
    bool canShiftBack,
    bool canShiftForward,
  ) {
    final bool showShiftButtons = simplifyAppBar || isAppBarExpanded;
    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        if (showShiftButtons && canShiftBack)
          _buildShiftButton(Icons.chevron_left_rounded, -1),
        Expanded(
          child: Semantics(
            identifier: 'date-text',
            button: true,
            child: InkWell(
              onTap: isSelectMode ? null : onDatePickerPressed,
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 48,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          controller.header,
                          style: TextStyle(
                            color: _ink,
                            fontSize: headerFontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    Icon(Icons.expand_more_rounded, color: _ink, size: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (showShiftButtons && canShiftForward)
          _buildShiftButton(Icons.chevron_right_rounded, 1),
      ],
    );
  }

  Widget _buildShiftButton(IconData icon, int direction) {
    return SizedBox(
      height: 48,
      width: 48,
      child: IconButton(
        icon: Icon(icon, color: _ink, size: 24),
        onPressed: () => controller.shiftInterval(direction),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
      ),
    );
  }

  Widget _buildBackground() {
    return ColorFiltered(
      colorFilter: ColorFilter.mode(
        Colors.black.withAlpha((255.0 * 0.1).round()),
        BlendMode.srcATop,
      ),
      child: Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            fit: BoxFit.cover,
            image: getBackgroundImage(controller.backgroundImageIndex),
          ),
        ),
      ),
    );
  }

  EdgeInsets _getTitlePadding(
    double headerPaddingBottom,
    bool canShiftBack,
    bool canShiftForward,
  ) {
    if (!isAppBarExpanded) {
      // When collapsed the title sits in the toolbar alongside the leading
      // widget (56 dp) — use the standard Material offset (56 + 16 = 72) so
      // the text doesn't slide behind the profile circle.
      return EdgeInsets.fromLTRB(15, 15, 15, headerPaddingBottom);
    }
    return EdgeInsets.fromLTRB(
      canShiftBack ? 0 : 15,
      15,
      canShiftForward ? 0 : 15,
      headerPaddingBottom,
    );
  }
}
