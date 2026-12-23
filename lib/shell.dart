import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_floating_bottom_bar/flutter_floating_bottom_bar.dart';
import 'package:local_auth/local_auth.dart';
import 'package:piggybank/components/animated-navigation-icon.dart';
import 'package:piggybank/components/classic-navigation-bar.dart';
import 'package:piggybank/components/floating-bar/floating-bottom-navigation-bar.dart';
import 'package:piggybank/components/floating-bar/floating-bar-body.dart';
import 'package:piggybank/components/floating-bar/floating-bar-items.dart';
import 'package:piggybank/components/floating-bar/floating-bar-tuning.dart';
import 'package:piggybank/components/tab-destination.dart';
import 'package:piggybank/components/tab-route-tracker.dart';
import 'package:piggybank/guide/guide-page.dart';
import 'package:piggybank/guide/tour.dart';
import 'package:piggybank/helpers/amount-input-utils.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/records/records-page.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:piggybank/settings/preferences-utils.dart';
import 'package:piggybank/start-screen.dart';
import 'package:piggybank/style.dart';
import 'package:piggybank/finance/finance-page.dart';
import 'package:piggybank/finance/finance-service.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/goal-sheets.dart';
import 'package:piggybank/calendar/calendar-page.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/records/add-record-page.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/statistics/insights-page.dart';
import 'package:piggybank/theme/astra-colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Shell extends StatefulWidget {
  @override
  ShellState createState() => ShellState();
}

class ShellState extends State<Shell> with WidgetsBindingObserver {
  static const MethodChannel _widgetActionChannel =
      MethodChannel('oinkoin/widget_action');

  /// Drives the bar hide/show for the in-app numeric keypad.
  final BottomBarController _bottomBarController = BottomBarController();

  /// Base look of the floating bottom bar. The blur, opacity, corner radius
  /// and edge margin come from the settings on top of it.
  final FloatingBarTuning _bottomBarTuning = FloatingBarTuning.oneUiMatte;

  /// [_bottomBarTuning] with the shape the user picked in the settings.
  FloatingBarTuning get _barTuning => _bottomBarTuning.copyWith(
        blur: ServiceConfig.bottomBarBlur.toDouble(),
        fillOpacity: ServiceConfig.bottomBarFillOpacity / 100,
        radius: ServiceConfig.bottomBarRadius.toDouble(),
        offset: ServiceConfig.bottomBarEdgeMargin.toDouble(),
      );

  /// Whether the bar drops its labels and shows the compact shape. Driven by
  /// the scroll direction of the visible page.
  final ValueNotifier<bool> _barCompact = ValueNotifier<bool>(false);

  /// Whether the floating bar has to stay out of the way: a keyboard is up, or
  /// the current tab is showing a page on top of its root. The bar is the tab
  /// bar, so it belongs to the tab roots; forms, lists of settings and editors
  /// get the full height.
  final ValueNotifier<bool> _barHidden = ValueNotifier<bool>(false);

  bool _systemKeyboardOpen = false;

  /// One per tab navigator, tracking the full-screen pages and modal sheets
  /// opened on it.
  late final List<TabRouteTracker> _tabRoutes = <TabRouteTracker>[
    for (int i = 0; i < 5; i++) TabRouteTracker(_updateBarVisibility),
  ];

  /// Set on the bar controller to undo its own show-on-scroll while typing.
  VoidCallback? _keyboardHideGuard;

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted) return;
    final bool open = (View.maybeOf(context)?.viewInsets.bottom ?? 0) > 0;
    if (open == _systemKeyboardOpen) return;
    _systemKeyboardOpen = open;
    _syncBottomBarVisibility();
  }

  /// Rebuilds the shell when a navigation bar setting changes, so switching
  /// between the floating and the classic bar, the label mode or the haptics
  /// takes effect immediately.
  void _listenToNavBarSettings() {
    for (final Listenable listenable in <Listenable>[
      ServiceConfig.floatingBottomBarNotifier,
      ServiceConfig.bottomBarLabelsModeNotifier,
      ServiceConfig.bottomBarStyleNotifier,
      ServiceConfig.navigationBarHapticsEnabledNotifier,
    ]) {
      listenable.addListener(_onNavBarSettingsChanged);
    }
  }

  void _onNavBarSettingsChanged() {
    if (mounted) setState(() {});
  }

  /// Singleton-like access for external refresh calls (e.g., quick actions).
  static ShellState? _instance;

  /// Returns the current ShellState instance, if mounted.
  static ShellState? get instance => _instance;

  static final _logger = Logger.withContext('Shell');

  /// Logical tabs. [_addTab] is not a tab: it opens the add-record page.
  static const _homeTab = 0,
      _calendarTab = 1,
      _addTab = 2,
      _insightsTab = 3,
      _financeTab = 4;

  int _currentIndex = _homeTab;
  final LocalAuthentication auth = LocalAuthentication();
  Future<bool>? authFuture;

  /// How long the app may stay in the background before it locks again. Long
  /// enough for the file picker and share sheet.
  static const _relockAfter = Duration(minutes: 1);
  DateTime? _backgroundedAt;

  /// True from the first unlock until the app locks again.
  bool _unlocked = false;
  bool _lockScreenOpen = false;

  /// Add action (launcher shortcut or widget) waiting for the unlock.
  static CategoryType? _pendingAdd;

  final GlobalKey<TabRecordsState> _tabRecordsKey = GlobalKey();
  final GlobalKey<CalendarPageState> _tabCalendarKey = GlobalKey();
  final GlobalKey<InsightsPageState> _tabInsightsKey = GlobalKey();
  final GlobalKey<FinancePageState> _tabFinanceKey = GlobalKey();

  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    for (int i = 0; i < 5; i++) GlobalKey<NavigatorState>(),
  ];

  Future<bool> _authenticate() async {
    // Skip biometric authentication on desktop platforms
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      return true;
    }

    var pref = await SharedPreferences.getInstance();
    var enableAppLock = PreferencesUtils.getOrDefault<bool>(
      pref,
      PreferencesKeys.enableAppLock,
    )!;
    if (enableAppLock) {
      try {
        final authResult = await auth.authenticate(
          localizedReason: 'Authenticate to access the app'.i18n,
          persistAcrossBackgrounding: true,
        );
        return authResult;
      } on LocalAuthException catch (e) {
        _logger.warning('App lock authentication failed (${e.code})');
        return false;
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _instance = this;
    authFuture = _authenticate();
    _listenToWidgetActions();
    // The in-app numeric keypad is drawn in an overlay above the shell, so the
    // floating bar hides itself while that keypad is open instead of sitting
    // behind it.
    inAppKeyboardOpen.addListener(_syncBottomBarVisibility);
    // The bar's own scroll handling shows it again when a list scrolls up or
    // settles at its start; while a keyboard is up it has to stay away.
    _keyboardHideGuard = keepBottomBarHiddenWhile(
      _bottomBarController,
      () => _barHidden.value,
    );
    floatingBarKeepVisible.addListener(_updateBarVisibility);
    WidgetsBinding.instance.addObserver(this);
    _listenToNavBarSettings();
  }

  @override
  void dispose() {
    inAppKeyboardOpen.removeListener(_syncBottomBarVisibility);
    floatingBarKeepVisible.removeListener(_updateBarVisibility);
    if (_keyboardHideGuard != null) {
      _bottomBarController.visibility.removeListener(_keyboardHideGuard!);
    }
    WidgetsBinding.instance.removeObserver(this);
    _barHidden.dispose();
    for (final Listenable listenable in <Listenable>[
      ServiceConfig.floatingBottomBarNotifier,
      ServiceConfig.bottomBarLabelsModeNotifier,
      ServiceConfig.bottomBarStyleNotifier,
      ServiceConfig.navigationBarHapticsEnabledNotifier,
    ]) {
      listenable.removeListener(_onNavBarSettingsChanged);
    }
    _barCompact.dispose();
    _bottomBarController.dispose();
    if (_instance == this) _instance = null;
    super.dispose();
  }

  /// Drops the labels while the page scrolls down, and brings them back only
  /// when it scrolls up again. Standing still, reaching either end of the list
  /// and flinging all leave the bar as it is.
  bool _handleShellScroll(ScrollNotification notification) {
    if (FloatingBarLabels.fromIndex(
          ServiceConfig.bottomBarLabelsModeNotifier.value,
        ) !=
        FloatingBarLabels.automatic) {
      return false;
    }
    if (notification is! ScrollUpdateNotification) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    final double delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    _setBarCompact(delta > 0);
    return false;
  }

  void _setBarCompact(bool compact) {
    if (_barCompact.value == compact) return;
    _barCompact.value = compact;
  }

  /// Keeps [_barHidden] in step with the keyboard, modal sheets and the current
  /// tab.
  ///
  /// Everything that can change the answer (a keyboard opening or closing, a
  /// page pushed or popped, a modal sheet opening or closing, a settings
  /// change) funnels through here, so there is one place to reason about when
  /// the bar is on screen.
  void _syncBottomBarVisibility() => _updateBarVisibility();

  /// Whether the current tab needs the bar out of the way: a page is open on
  /// top of its root (unless the bar is being edited), or a modal bottom sheet
  /// is covering the bottom edge.
  bool get _currentTabHidesBar {
    final TabRouteTracker tracker = _tabRoutes[_currentIndex];
    // The docked bar sits below sheets already; only the floating one overlaps.
    return (tracker.hasModalSheet && ServiceConfig.floatingBottomBar) ||
        (tracker.hasSubPage && !floatingBarKeepVisible.value);
  }

  /// Puts the bar away while a keyboard is up, a modal sheet is open or the
  /// current tab is deeper than its root, and back otherwise.
  ///
  /// Safe to call from a layout or navigation callback: it only touches the
  /// notifier and moves the bar on the next frame.
  void _updateBarVisibility() {
    if (!mounted) return;
    final bool hide =
        inAppKeyboardOpen.value ||
        _systemKeyboardOpen ||
        _currentTabHidesBar;
    if (_barHidden.value != hide) _barHidden.value = hide;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (hide) {
        _bottomBarController.hide();
      } else {
        _bottomBarController.show();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Opens the add-record page for [type] once the app is unlocked. Shortcuts
  /// and widgets come through here so they can never skip the app lock.
  static void requestAdd(CategoryType type) {
    _pendingAdd = type;
    _instance?._openPendingAdd();
  }

  static CategoryType _typeOf(String? action) =>
      action == 'add_income' ? CategoryType.income : CategoryType.expense;

  /// Home screen widget taps arrive either pushed while running or stashed for
  /// a cold start.
  Future<void> _listenToWidgetActions() async {
    _widgetActionChannel.setMethodCallHandler((call) async {
      if (call.method == 'openAddFlow') {
        requestAdd(_typeOf(call.arguments as String?));
      }
    });
    try {
      final action = await _widgetActionChannel.invokeMethod<String>(
        'getInitialAction',
      );
      if (action != null) requestAdd(_typeOf(action));
    } catch (_) {
      // Only Android implements the channel.
    }
  }

  void _openPendingAdd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final type = _pendingAdd;
      if (!mounted || !_unlocked || _lockScreenOpen || type == null) return;
      _pendingAdd = null;
      openAdd(type: type);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _tourOpen = false;

  /// A new installation begins with the tour, unless the app was opened to
  /// add a record; then it waits for the next start.
  void _startFirstTour() {
    final prefs = ServiceConfig.sharedPreferences;
    if (!(prefs?.getBool(PreferencesKeys.tourPending) ?? false)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pendingAdd == null && !_addOpen) startTour();
    });
  }

  /// Points at the main controls of the home page. Safe to call from any page
  /// of a tab.
  Future<void> startTour() async {
    if (_tourOpen) return;
    _tourOpen = true;
    var readMore = false;
    try {
      // The records may take a moment; the welcome does not wait for them.
      unawaited(showHome());
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      readMore = await showTour(context);
      // Only now: a tour cut short by a closed app is offered again.
      await ServiceConfig.sharedPreferences?.remove(
        PreferencesKeys.tourPending,
      );
    } finally {
      _tourOpen = false;
    }
    if (!mounted || !readMore) return;
    await _currentNavigator?.push<void>(
      MaterialPageRoute(builder: (_) => const GuidePage()),
    );
  }

  Future<void> showHome() => _showTab(_homeTab);
  Future<void> showCalendar() => _showTab(_calendarTab);
  Future<void> showInsights() => _showTab(_insightsTab);

  Future<void> showFinance(FinanceSection section) async {
    final refreshed = _showTab(_financeTab);
    // A tab opened for the first time exists after the next frame.
    if (_tabFinanceKey.currentState == null) {
      await WidgetsBinding.instance.endOfFrame;
    }
    _tabFinanceKey.currentState?.show(section);
    await refreshed;
  }

  /// Leaves the open pages of the current tab and shows the first page of
  /// [tab].
  Future<void> _showTab(int tab) {
    _currentNavigator?.popUntil((route) => route.isFirst);
    _navigatorKeys[tab].currentState?.popUntil((route) => route.isFirst);
    return _selectDestination(tab);
  }

  bool _addOpen = false;

  Future<void> openAdd({
    CategoryType type = CategoryType.expense,
    DateTime? date,
  }) async {
    if (_addOpen) return;
    _addOpen = true;
    var saved = false;
    try {
      saved = await Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => AddRecordPage(type: type, initialDate: date),
        ),
      ) ?? false;
    } finally {
      _addOpen = false;
    }
    if (!mounted) return;
    await _refreshTab();
    if (saved && _currentIndex != _financeTab) await _celebrateIfReached();
  }

  /// An entry can reach a milestone. The complete calculation only runs while
  /// there is one to reach.
  Future<void> _celebrateIfReached() async {
    try {
      final open = (await FinanceService.items()).whereType<Milestone>().any(
        (m) => m.goal != MilestoneGoal.custom && !m.celebrated,
      );
      if (!open) return;
      final summary = await FinanceService.load();
      if (mounted) await celebrate(context, summary);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not check the milestones');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final since = _backgroundedAt;
      _backgroundedAt = null;
      if (since != null && DateTime.now().difference(since) >= _relockAfter) {
        _relock();
      }
    }
  }

  /// Covers every open page with the lock screen after a long absence, keeping
  /// what the user was doing underneath.
  Future<void> _relock() async {
    if (!_unlocked || _lockScreenOpen || !mounted) return;
    final prefs = ServiceConfig.sharedPreferences;
    final locks =
        prefs != null &&
        PreferencesUtils.getOrDefault<bool>(
          prefs,
          PreferencesKeys.enableAppLock,
        )!;
    if (!locks || !(Platform.isAndroid || Platform.isIOS)) return;
    _lockScreenOpen = true;
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => _LockScreen(authenticate: _authenticate),
      ),
    );
    _lockScreenOpen = false;
    if (mounted) _openPendingAdd();
  }

  /// Refreshes the home tab's records list (e.g., after a quick action added a record).
  void refreshHomeTab() {
    _tabRecordsKey.currentState?.onTabChange();
  }

  List<TabDestination> _bottomBarDestinations() {
    return <TabDestination>[
      TabDestination(
        logicalIndex: _homeTab,
        semanticsIdentifier: 'home-tab',
        label: 'Home'.i18n,
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
        motion: NavigationIconMotion.bounce,
      ),
      TabDestination(
        logicalIndex: _calendarTab,
        semanticsIdentifier: 'calendar-tab',
        label: 'Calendar'.i18n,
        icon: Icons.calendar_today_outlined,
        selectedIcon: Icons.calendar_today,
        motion: NavigationIconMotion.bounce,
      ),
      TabDestination(
        logicalIndex: _addTab,
        semanticsIdentifier: 'add-record',
        label: 'Add a new record'.i18n,
        icon: Icons.add,
        selectedIcon: Icons.add,
        motion: NavigationIconMotion.bounce,
        isAction: true,
      ),
      TabDestination(
        logicalIndex: _insightsTab,
        semanticsIdentifier: 'insights-tab',
        label: 'Insights'.i18n,
        icon: Icons.bar_chart_outlined,
        selectedIcon: Icons.bar_chart,
        motion: NavigationIconMotion.bounce,
      ),
      TabDestination(
        logicalIndex: _financeTab,
        semanticsIdentifier: 'finance-tab',
        label: 'Finance'.i18n,
        icon: Icons.account_balance_wallet_outlined,
        selectedIcon: Icons.account_balance_wallet,
        motion: NavigationIconMotion.mirror,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: authFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          // Show a loading spinner while authenticating
          return Scaffold(body: Center(child: CircularProgressIndicator()));
        } else if (snapshot.hasError || !(snapshot.data ?? false)) {
          return _LockScreen(
            onRetry: () => setState(() => authFuture = _authenticate()),
          );
        } else {
          // Authentication successful, build the main UI
          if (!_unlocked) {
            _unlocked = true;
            _openPendingAdd();
            _startFirstTour();
          }
          return _buildMainUI(context);
        }
      },
    );
  }

  Widget _buildMainUI(BuildContext context) {
    ThemeData themeData = Theme.of(context);
    MaterialThemeInstance.currentTheme = themeData;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, dynamic result) async {
        if (didPop) {
          return;
        }

        final NavigatorState? currentNavigator = _currentNavigator;

        // Check if the current tab's navigator can pop.
        // Use maybePop so inner PopScopes (e.g., in-app keyboard) can intercept first.
        if (currentNavigator != null && currentNavigator.canPop()) {
          await currentNavigator.maybePop();
          return;
        }

        // At the root of the current tab's navigator.
        // Use maybePop to respect inner PopScopes (e.g., select mode in records).
        if (currentNavigator != null) {
          final bool handled = await currentNavigator.maybePop();
          if (handled) return;
        }

        if (_currentIndex != 0) {
          // If we're at the root of a non-Home tab, navigate to Home
          setState(() {
            _currentIndex = 0;
          });
        } else {
          // We're at the root of Home tab - exit the app
          SystemNavigator.pop();
        }
      },
      child: Builder(
        builder: (context) {
          final List<TabDestination> destinations = _bottomBarDestinations();
          final int selected = destinations.indexWhere(
            (destination) => destination.logicalIndex == _currentIndex,
          );
          final int selectedIndex = selected < 0 ? 0 : selected;
          void onSelected(int index) =>
              _selectDestination(destinations[index].logicalIndex);
          // Rebuilt on every settings change (see _listenToNavBarSettings).
          final bool floatingBar = ServiceConfig.floatingBottomBarNotifier.value;
          final FloatingBarLabels labelsMode = FloatingBarLabels.fromIndex(
            ServiceConfig.bottomBarLabelsModeNotifier.value,
          );

          if (!floatingBar) {
            return ValueListenableBuilder<bool>(
              valueListenable: _barHidden,
              child: _buildTabStack(),
              builder: (context, hidden, tabs) {
                final media = MediaQuery.of(context);
                return Scaffold(
                  resizeToAvoidBottomInset: false,
                  // The docked bar already reserves its own space, so pages
                  // get no bottom clearance to add on top of it.
                  body: MediaQuery(
                    data: media.copyWith(
                      padding: media.padding.copyWith(bottom: 0),
                    ),
                    child: SafeArea(
                      // In landscape the system navigation bar (3-button mode)
                      // sits on the side of the screen. Pad horizontally so
                      // body content never extends behind it.
                      top: false,
                      bottom: false,
                      // Without the bar, the system inset is left to clear.
                      minimum: EdgeInsets.only(
                        bottom: hidden ? media.padding.bottom : 0,
                      ),
                      child: tabs!,
                    ),
                  ),
                  bottomNavigationBar: hidden
                      ? null
                      : ClassicNavigationBar(
                          destinations: destinations,
                          selectedIndex: selectedIndex,
                          onSelected: onSelected,
                        ),
                );
              },
            );
          }

          return Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: _barCompact,
              builder: (context, scrolledDown, _) =>
                  ValueListenableBuilder<bool>(
                    valueListenable: _barHidden,
                    builder: (context, hidden, _) =>
                        FloatingBottomNavigationBar(
                          controller: _bottomBarController,
                          body: _buildTabStack(),
                          destinations: destinations,
                          selectedIndex: selectedIndex,
                          onSelected: onSelected,
                          onScroll: _handleShellScroll,
                          compact: labelsMode.hidesLabels(
                            scrolledDown: scrolledDown,
                          ),
                          insetHidden: hidden,
                          tuning: _barTuning,
                          theme: themeData,
                          hapticsEnabled: ServiceConfig
                              .navigationBarHapticsEnabledNotifier
                              .value,
                        ),
                  ),
            ),
          );
        },
      ),
    );
  }

  /// The navigator of the tab the user is looking at.
  NavigatorState? get _currentNavigator =>
      _navigatorKeys[_currentIndex].currentState;

  /// Tabs opened so far. The others are not built until the user goes there,
  /// so a cold start only loads the home page.
  final Set<int> _opened = {_homeTab};

  /// The tab navigators, kept alive so each tab keeps its scroll and
  /// navigation state. Only the current one is painted and ticked, and each one
  /// reports its route depth so the bar knows when to step aside.
  Widget _buildTabStack() {
    _opened.add(_currentIndex);
    return Stack(
      children: <Widget>[
        _tab(
          _homeTab,
          () => TabRecords(
            key: _tabRecordsKey,
            onAdd: (date) => openAdd(date: date),
          ),
        ),
        _tab(
          _calendarTab,
          () => CalendarPage(
            key: _tabCalendarKey,
            onAdd: (date) => openAdd(date: date),
          ),
        ),
        _tab(_insightsTab, () => InsightsPage(key: _tabInsightsKey)),
        _tab(_financeTab, () => FinancePage(key: _tabFinanceKey)),
      ],
    );
  }

  /// One tab of [_buildTabStack].
  Widget _tab(int index, Widget Function() page) {
    if (!_opened.contains(index)) return const SizedBox.shrink();
    return Offstage(
      offstage: _currentIndex != index,
      child: TickerMode(
        enabled: _currentIndex == index,
        child: Navigator(
          key: _navigatorKeys[index],
          observers: <NavigatorObserver>[_tabRoutes[index]],
          onGenerateRoute: (settings) =>
              MaterialPageRoute(builder: (_) => page()),
        ),
      ),
    );
  }

  /// Switches the visible tab, refreshes its data and expands the floating
  /// bar, so a freshly opened tab starts with its labels. Tapping the current
  /// tab again returns to its first page.
  Future<void> _selectDestination(int logicalIndex) async {
    if (logicalIndex == _addTab) {
      final day = _currentIndex == _calendarTab
          ? _tabCalendarKey.currentState?.selectedDay
          : null;
      return openAdd(date: day);
    }
    if (logicalIndex == _currentIndex) {
      _currentNavigator?.popUntil((route) => route.isFirst);
    }
    setState(() => _currentIndex = logicalIndex);
    _setBarCompact(false);
    _updateBarVisibility();
    await _refreshTab();
  }

  /// Reloads the visible tab after its data may have changed elsewhere.
  Future<void> _refreshTab() async {
    switch (_currentIndex) {
      case _homeTab:
        await _tabRecordsKey.currentState?.onTabChange();
      case _calendarTab:
        await _tabCalendarKey.currentState?.reload();
      case _insightsTab:
        await _tabInsightsKey.currentState?.reload();
      case _financeTab:
        await _tabFinanceKey.currentState?.reload();
    }
  }
}

/// Shown while the app is locked. With [authenticate] it asks by itself and
/// closes on success; with [onRetry] the caller owns the attempt.
class _LockScreen extends StatefulWidget {
  const _LockScreen({this.authenticate, this.onRetry});

  final Future<bool> Function()? authenticate;
  final VoidCallback? onRetry;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    StartScreen.release();
    if (widget.authenticate != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
    }
  }

  Future<void> _ask() async {
    final authenticate = widget.authenticate;
    if (authenticate == null) return widget.onRetry?.call();
    if (_asking || !mounted) return;
    setState(() => _asking = true);
    final unlocked = await authenticate();
    if (!mounted) return;
    setState(() => _asking = false);
    if (unlocked) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 64, color: colors.muted),
              const SizedBox(height: 16),
              Text('The app is locked'.i18n),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _asking ? null : _ask,
                child: Text('Unlock'.i18n),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
