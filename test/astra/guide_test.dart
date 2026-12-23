import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybank/components/classic-navigation-bar.dart';
import 'package:piggybank/finance/finance-page.dart';
import 'package:piggybank/guide/guide-page.dart';
import 'package:piggybank/guide/guide-topics.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/records/add-record-page.dart';
import 'package:piggybank/services/product-defaults.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:piggybank/settings/settings-page.dart';
import 'package:piggybank/shell.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Asia/Taipei';
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<SharedPreferences> prepare(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues({
      PreferencesKeys.defaultCurrency: 'TWD',
      PreferencesKeys.walletsEnabled: false,
      PreferencesKeys.enableFloatingBottomBar: false,
      ...values,
    });
    final prefs = await SharedPreferences.getInstance();
    ServiceConfig.sharedPreferences = prefs;
    ServiceConfig.initFloatingBottomBar();
    ServiceConfig.initBudgetsEnabled();
    ServiceConfig.currencyLocale = const Locale('en', 'US');
    ServiceConfig.perCurrencyNumberFormatCache.clear();
    setNumberFormatCache();
    await TestDatabaseHelper.setupTestDatabase();
    return prefs;
  }

  /// Lets the real database finish, then draws the result.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: page,
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await settle(tester);
  }

  /// Scrolls the tutorial until [finder] can be tapped.
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find
          .descendant(
            of: find.byType(GuidePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(finder);
    await tester.pump();
  }

  test('only an installation without records is offered the tour', () async {
    final prefs = await prepare({});
    await ProductDefaults.apply(prefs);
    expect(prefs.getBool(PreferencesKeys.tourPending), isTrue);

    // It is decided once.
    await prefs.remove(PreferencesKeys.tourPending);
    await ProductDefaults.apply(prefs);
    expect(prefs.containsKey(PreferencesKeys.tourPending), isFalse);
  });

  test('every topic has steps and an existing picture', () async {
    await prepare({});
    final topics = [for (final group in guideGroups()) ...group.topics];
    expect(topics.map((t) => t.title).toSet().length, topics.length);
    for (final topic in topics) {
      expect(topic.steps, isNotEmpty, reason: topic.title);
      expect(
        File(StickerCatalog.assetFor(topic.sticker)).existsSync(),
        isTrue,
        reason: topic.sticker,
      );
    }
  });

  testWidgets('a new user walks through the tour, with either bar', (
    tester,
  ) async {
    late SharedPreferences prefs;
    await tester.runAsync(() async {
      prefs = await prepare({PreferencesKeys.tourPending: true});
    });
    await open(tester, Shell());

    // Both in one test: the home page queues its updates in a static future,
    // which stops with the clock of the test that created it.
    for (final floating in [false, true]) {
      if (floating) {
        ServiceConfig.floatingBottomBarNotifier.value = true;
        addTearDown(
          () => ServiceConfig.floatingBottomBarNotifier.value = false,
        );
        await settle(tester);
        ShellState.instance!.startTour();
        await settle(tester);
      }
      expect(find.text('Welcome to Astra Ledger'), findsOneWidget);
      final seen = <String>[];
      while (find.text('Next').evaluate().isNotEmpty) {
        await tap(tester, find.text('Next'));
        final card = find
            .ancestor(
              of: find.byType(FilledButton),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        seen.add(
          tester
              .widget<Text>(
                find.descendant(of: card, matching: find.byType(Text)).first,
              )
              .data!,
        );
        // The text never covers the bar while it points at it.
        if (!floating &&
            ['Calendar', 'Insights', 'Finance'].contains(seen.last)) {
          expect(
            tester.getBottomLeft(card).dy,
            lessThanOrEqualTo(
              tester.getTopLeft(find.byType(ClassicNavigationBar)).dy + 8,
            ),
          );
        }
      }
      expect(seen, [
        'Add a new record',
        'Monthly budget',
        'Choose a month',
        'Calendar',
        'Insights',
        'Finance',
        'Settings',
      ]);
      expect(prefs.containsKey(PreferencesKeys.tourPending), !floating);

      await tap(tester, find.text('See every feature'));
      expect(find.byType(GuidePage), findsOneWidget);
      expect(prefs.containsKey(PreferencesKeys.tourPending), isFalse);
    }
    await settle(tester);
  });

  testWidgets('skipping counts as seen, and nobody else is interrupted', (
    tester,
  ) async {
    late SharedPreferences prefs;
    await tester.runAsync(() async {
      prefs = await prepare({PreferencesKeys.tourPending: true});
    });
    await open(tester, Shell());
    await tap(tester, find.text('Skip'));
    expect(find.text('Welcome to Astra Ledger'), findsNothing);
    expect(prefs.containsKey(PreferencesKeys.tourPending), isFalse);

    await tester.pumpWidget(const SizedBox());
    await open(tester, Shell());
    expect(find.text('Skip'), findsNothing);
    await settle(tester);
  });

  testWidgets('settings lead to a topic, and Try it to the feature', (
    tester,
  ) async {
    await tester.runAsync(() => prepare({}));
    await open(tester, Shell());
    await tap(tester, find.byTooltip('Settings'));
    expect(find.byType(TabSettings), findsOneWidget);
    await tap(tester, find.text('Tutorial'));

    await tap(tester, find.text('Add a new record'));
    await tap(tester, find.text('Try it'));
    expect(find.byType(AddRecordPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    // Closing the feature returns to the tutorial.
    await tap(tester, find.text('Next'));
    expect(find.text('Categories'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    await reveal(tester, find.text('Milestones'));
    await tap(tester, find.text('Milestones'));
    await tap(tester, find.text('Try it'));
    expect(find.byType(GuideTopicPage), findsNothing);
    expect(find.byType(FinancePage), findsOneWidget);
    expect(find.text('New milestone'), findsOneWidget);

    // The tour can be repeated from any tab.
    await tap(tester, find.byTooltip('Settings').last);
    await tap(tester, find.text('Tutorial'));
    await tap(tester, find.text('Take the tour'));
    expect(find.text('Welcome to Astra Ledger'), findsOneWidget);
    expect(find.byType(GuidePage), findsNothing);
    await tap(tester, find.text('Skip'));
    await settle(tester);
  });

  for (final (brightness, size) in [
    (Brightness.light, const Size(320, 568)),
    (Brightness.dark, const Size(320, 568)),
    (Brightness.dark, const Size(640, 330)),
  ]) {
    testWidgets('tour and tutorial fit a small ${brightness.name} screen $size '
        'with large text', (tester) async {
      await tester.runAsync(() => prepare({PreferencesKeys.tourPending: true}));
      await open(
        tester,
        Shell(),
        size: size,
        textScale: 2,
        brightness: brightness,
      );
      while (find.text('Next').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('Next'));
        await tap(tester, find.text('Next'));
      }
      await tester.ensureVisible(find.text('See every feature'));
      await tap(tester, find.text('See every feature'));
      final first = find.descendant(
        of: find.byType(GuidePage),
        matching: find.text('Add a new record'),
      );
      await reveal(tester, first);
      await tap(tester, first);
      while (find.text('Next').evaluate().isNotEmpty) {
        await tap(tester, find.text('Next'));
      }
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await settle(tester);
    });
  }
}
