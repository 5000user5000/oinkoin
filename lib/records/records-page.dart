import 'package:piggybank/components/floating-bar/floating-bar-body.dart';
import 'dart:core';

import 'package:flutter/material.dart';
import 'package:piggybank/budgets/monthly-budget-card.dart';
import 'package:piggybank/budgets/monthly-budget.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/settings/constants/homepage-time-interval.dart';
import 'package:piggybank/services/home-widget-service.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/start-screen.dart';

import '../models/wallet.dart';
import '../profiles/profiles-page.dart';
import '../services/profile-service.dart';
import '../services/service-config.dart';
import 'components/days-summary-box-card.dart';
import 'components/period-panel.dart';
import 'components/records-day-list.dart';
import 'components/tab_records_app_bar.dart';
import 'components/tab_records_search_app_bar.dart';
import 'components/tab_records_selection_app_bar.dart';
import 'controllers/tab_records_controller.dart';

class TabRecords extends StatefulWidget {
  /// The home page: what is left to spend this month, the totals of the chosen
  /// period and its records grouped per day.
  const TabRecords({super.key, this.onAdd, this.onOpenBudgets});

  /// Opens the add-record page, dated [date] when given.
  final void Function(DateTime? date)? onAdd;
  final VoidCallback? onOpenBudgets;

  @override
  TabRecordsState createState() => TabRecordsState();
}

class TabRecordsState extends State<TabRecords> {
  static final _logger = Logger.withContext('TabRecords');

  late final TabRecordsController _controller;
  late final AppLifecycleListener _listener;
  bool _isAppBarExpanded = true;
  bool _isSelectMode = false;
  Set<String> _selectedRecordIds = {};

  MonthlyBudget? _budget;
  int _budgetRevision = -1;

  @override
  void initState() {
    super.initState();
    _controller = TabRecordsController(onStateChanged: _onControllerChanged);

    _listener = AppLifecycleListener(
      onStateChange: _handleOnResume,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.initialize();
      _controller.runAutomaticBackup(context);
      // Paint home screen widgets on cold start too, not just on resume.
      HomeWidgetService.refreshAll();
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    if (_budgetRevision != _controller.revision) {
      _budgetRevision = _controller.revision;
      _loadBudget();
    }
  }

  Future<void> _loadBudget() async {
    final revision = _budgetRevision;
    try {
      final budget = await MonthlyBudget.load();
      if (mounted && revision == _budgetRevision) {
        setState(() => _budget = budget);
      }
    } catch (e, st) {
      _logger.handle(e, st, 'Could not load the monthly budget');
    }
    StartScreen.release();
  }

  Future<void> _editBudget() async {
    final budget = _budget;
    if (budget == null) return;
    if (await showMonthlyBudgetSheet(context, budget)) {
      await _loadBudget();
      HomeWidgetService.refreshAll();
    }
  }

  void _handleOnResume(AppLifecycleState value) {
    if (value == AppLifecycleState.resumed) {
      _controller.onResume();
      HomeWidgetService.refreshAll();
    }
  }

  @override
  void dispose() {
    _listener.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _enterSelectMode(String id) {
    _logger.debug('Entering select mode, initial record ID: $id');
    setState(() {
      _isSelectMode = true;
      _selectedRecordIds = {id};
    });
  }

  void _exitSelectMode() {
    _logger.debug(
        'Exiting select mode (${_selectedRecordIds.length} records were selected)');
    setState(() {
      _isSelectMode = false;
      _selectedRecordIds = {};
    });
  }

  void _toggleRecord(String id) {
    setState(() {
      if (_selectedRecordIds.contains(id)) {
        _selectedRecordIds.remove(id);
      } else {
        _selectedRecordIds.add(id);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedRecordIds = _controller.filteredRecords
          .where((r) => r?.id != null)
          .map((r) => r!.id!)
          .toSet();
    });
  }

  Future<void> _batchDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text("Delete records?".i18n),
        content: Text("Are you sure you want to delete %s record(s)?"
            .i18n
            .fill([_selectedRecordIds.length.toString()])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text("Cancel".i18n),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text("Delete".i18n),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    // Copy IDs before async operations
    final idsToDelete = List<String>.from(_selectedRecordIds);
    _logger.info('Batch deleting ${idsToDelete.length} records');

    // Exit select mode immediately
    if (mounted) {
      _exitSelectMode();
    }

    // Batch delete in database
    try {
      await ServiceConfig.database.deleteRecordsInBatch(idsToDelete);
      // Refresh list after deletion complete
      if (mounted) {
        await _controller.updateRecurrentRecordsAndFetchRecords();
        if (mounted) {
          setState(() {});
        }
      }
    } catch (e, st) {
      _logger.handle(e, st, 'Error during batch delete');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error deleting records: $e')),
        );
      }
    }
  }

  Future<void> _batchDuplicate() async {
    // Copy IDs before async operations
    final idsToDuplicate = List<String>.from(_selectedRecordIds);
    _logger.info(
        'Batch duplicating ${idsToDuplicate.length} records');

    // Exit select mode immediately
    if (mounted) {
      _exitSelectMode();
    }

    try {
      // Batch duplicate in database
      await ServiceConfig.database.duplicateRecordsInBatch(idsToDuplicate);
      // Refresh list after duplication complete
      if (mounted) {
        await _controller.updateRecurrentRecordsAndFetchRecords();
        if (mounted) {
          setState(() {});
        }
      }
    } catch (e, st) {
      _logger.handle(e, st, 'Error during batch duplicate');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error duplicating records: $e')),
        );
      }
    }
  }

  Future<void> _batchMoveToWallet() async {
    final wallets = await ServiceConfig.database
        .getAllWallets(profileId: ProfileService.instance.activeProfileId);
    if (!mounted) return;
    final chosenWallet = await showDialog<Wallet>(
      context: context,
      builder: (_) => _WalletPickerDialog(wallets: wallets),
    );
    if (chosenWallet == null) return;

    // Copy IDs before async operations
    final idsToMove = List<String>.from(_selectedRecordIds);
    _logger.info(
        'Batch moving ${idsToMove.length} records to another wallet');

    // Exit select mode immediately
    if (mounted) {
      _exitSelectMode();
    }

    try {
      // Batch update wallet IDs (skips transfers with filter in DB)
      await ServiceConfig.database
          .updateRecordWalletInBatch(idsToMove, chosenWallet.id);
      // Refresh list after all updates complete
      if (mounted) {
        await _controller.updateRecurrentRecordsAndFetchRecords();
        if (mounted) {
          setState(() {});
        }
      }
    } catch (e, st) {
      _logger.handle(e, st, 'Error during batch move to wallet');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error moving records: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSelectMode,
      onPopInvokedWithResult: (bool didPop, dynamic result) {
        if (!didPop && _isSelectMode) {
          _exitSelectMode();
        }
      },
      child: Scaffold(
        body: _buildBody(),
        appBar: _buildAppBar(),
      ),
    );
  }

  Widget _buildBody() {
    return GestureDetector(
      onHorizontalDragEnd: (DragEndDetails details) {
        // Swipe left to right (positive velocity) = shift back (-1)
        // Swipe right to left (negative velocity) = shift forward (+1)
        if (details.primaryVelocity != null) {
          if (details.primaryVelocity! > 500) {
            // Swiped left to right - go back
            if (_controller.canShiftBack()) {
              _controller.shiftInterval(-1);
            }
          } else if (details.primaryVelocity! < -500) {
            // Swiped right to left - go forward
            if (_controller.canShiftForward()) {
              _controller.shiftInterval(1);
            }
          }
        }
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: NotificationListener<ScrollNotification>(
          key: ValueKey(_controller.header),
          onNotification: (scrollInfo) {
            final isExpanded = scrollInfo.metrics.pixels < 100;
            if (_isAppBarExpanded != isExpanded) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  setState(() {
                    _isAppBarExpanded = isExpanded;
                  });
                }
              });
            }
            // Keep bubbling: the shell listens for the scroll direction to
            // collapse the floating bar.
            return false;
          },
          child: CustomScrollView(
            slivers: _buildSlivers(),
          ),
        ),
      ),
    );
  }

  Future<void> _onRecordListBack() async {
    await _controller.updateRecurrentRecordsAndFetchRecords();
    HomeWidgetService.refreshAll();
  }

  List<Widget> _buildSlivers() {
    return <Widget>[
      if (!_controller.isSearchingEnabled) _buildMainSliverAppBar(),
      if (_showBudget) _buildBudgetCard(),
      _buildSummarySection(),
      if (_controller.filteredRecords.isEmpty && _controller.revision > 0)
        _buildEmptyState(),
      RecordsDayList(
        _controller.filteredRecords,
        onListBackCallback: _onRecordListBack,
        walletCurrencyMap: _controller.walletCurrencyMap,
        isSelectMode: _isSelectMode,
        selectedRecordIds: _selectedRecordIds,
        onRecordLongPressed: _enterSelectMode,
        onRecordTapped: _toggleRecord,
        onDateTapped: widget.onAdd,
      ),
      const SliverToBoxAdapter(child: BottomBarSpacer(extra: 16)),
    ];
  }

  Widget _buildMainSliverAppBar() {
    return TabRecordsAppBar(
      controller: _controller,
      isAppBarExpanded: _isAppBarExpanded,
      simplifyAppBar: !ServiceConfig.showHomepageImage,
      profileName: _controller.activeProfileName,
      onProfileTapped: () => _navigateToProfilesPage(),
      onDatePickerPressed: () => _showDatePicker(),
      onSearchPressed: () => _controller.startSearch(),
      onSettingsClosed: _onSettingsClosed,
      isSelectMode: _isSelectMode,
      selectedCount: _selectedRecordIds.length,
      onClose: _exitSelectMode,
      onDelete: _batchDelete,
      onSelectAll: _selectAll,
      onDuplicate: _batchDuplicate,
      onMoveToWallet: (ServiceConfig.isPremium && ServiceConfig.walletsEnabled)
          ? _batchMoveToWallet
          : null,
    );
  }

  Future<void> _navigateToProfilesPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfilesPage()),
    );
    await _onSettingsClosed();
  }

  /// The active profile, formats or data may have changed.
  Future<void> _onSettingsClosed() async {
    if (!mounted) return;
    await _controller.reloadProfileName();
    await _controller.onTabChange();
  }

  bool get _showBudget =>
      _budget != null &&
      _controller.isCurrentMonth &&
      !_controller.isSearchingEnabled;

  Widget _buildBudgetCard() => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: MonthlyBudgetCard(
        status: _budget!,
        onEdit: ServiceConfig.budgetsEnabled ? _editBudget : null,
      ),
    ),
  );

  PreferredSizeWidget? _buildAppBar() {
    if (!_controller.isSearchingEnabled) return null;

    if (_isSelectMode) {
      return TabRecordsSelectionAppBar(
        selectedCount: _selectedRecordIds.length,
        onClose: _exitSelectMode,
        onDelete: _batchDelete,
        onSelectAll: _selectAll,
        onDuplicate: _batchDuplicate,
        onMoveToWallet:
            (ServiceConfig.isPremium && ServiceConfig.walletsEnabled)
                ? _batchMoveToWallet
                : null,
      );
    }

    return TabRecordsSearchAppBar(
      controller: _controller,
      onBackPressed: () => _controller.stopSearch(),
      onDatePickerPressed: () => _showDatePicker(),
      onStatisticsPressed: () => _controller.navigateToStatisticsPage(context),
      onExport: (format) => _controller.export(context, format),
      onFilterPressed: () => _controller.showFilterModal(context),
      hasActiveFilters: _controller.hasActiveFilters,
    );
  }

  Widget _buildSummarySection() {
    // Hide the wallet/accounts bar when the wallets feature is disabled or the
    // "Show wallet bar on the homepage" toggle is off. The Income/Expenses/
    // Balance stats are always shown.
    final showWalletBar =
        ServiceConfig.walletsEnabled && ServiceConfig.showWalletBarOnHomepage;
    return SliverToBoxAdapter(
      child: DaysSummaryBox(
        _controller.overviewRecords ?? _controller.filteredRecords,
        periodLabel: _controller.overviewLabel,
        walletLabel: _controller.walletRowLabel,
        walletBalanceString: _controller.selectedWalletsBalanceString,
        walletBalance: _controller.selectedWalletsBalance,
        walletCurrencyMap: _controller.walletCurrencyMap,
        onWalletRowTap: () => _controller.navigateToWalletPicker(context),
        showWalletRow: showWalletBar,
      ),
    );
  }

  Widget _buildEmptyState() {
    return SliverToBoxAdapter(
      child: Column(
        children: [
          const SizedBox(height: 24),
          Image.asset('assets/images/no_entry.png', width: 160),
          const SizedBox(height: 10),
          Text(
            "No entries yet.".i18n,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17),
          ),
        ],
      ),
    );
  }

  Future<void> _showDatePicker() async {
    final choice = await showPeriodPanel(
      context,
      selected: _controller.customIntervalFrom ??
          calculateMonthCycle(
            DateTime.now(),
            getHomepageRecordsMonthStartDay(),
          ).first,
      monthSelected:
          _controller.activePeriod == HomepageTimeInterval.CurrentMonth,
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case MonthChoice(:final month):
        await _controller.showMonth(month);
      case YearChoice(:final year):
        await _controller.showYear(year);
      case AllTimeChoice():
        await _controller.showAllTime();
      case CustomRangeChoice():
        final from = _controller.customIntervalFrom;
        final to = _controller.customIntervalTo;
        final range = await pickDateRange(
          context,
          initial: from == null || to == null
              ? null
              : DateTimeRange(start: from, end: to),
        );
        if (!mounted || range == null) return;
        await _controller.showRange(range.start, range.end);
    }
  }

  // Public method for external navigation callbacks
  onTabChange() async {
    await _controller.onTabChange();
  }
}

class _WalletPickerDialog extends StatelessWidget {
  final List<Wallet> wallets;

  const _WalletPickerDialog({required this.wallets});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Choose wallet'.i18n),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: wallets.length,
          itemBuilder: (context, index) {
            final wallet = wallets[index];
            return ListTile(
              title: Text(wallet.name),
              onTap: () => Navigator.pop(context, wallet),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel'.i18n),
        ),
      ],
    );
  }
}
