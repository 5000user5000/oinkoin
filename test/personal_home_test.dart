import 'package:piggybank/components/inapp-keyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/records/components/days-summary-box-card.dart';
import 'package:piggybank/records/components/tab_records_app_bar.dart';
import 'package:piggybank/records/components/period-panel.dart';
import 'package:piggybank/services/ledger-query.dart';
import 'package:piggybank/records/controllers/tab_records_controller.dart';
import 'package:piggybank/services/csv-category-style.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/homepage-time-interval.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'helpers/test_database.dart';

class _PeriodController extends TabRecordsController {
  _PeriodController() : super(onStateChanged: () {});

  int refreshes = 0;

  @override
  Future<void> updateRecurrentRecordsAndFetchRecords() async {
    refreshes++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Asia/Taipei';
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await TestDatabaseHelper.setupTestDatabase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ServiceConfig.sharedPreferences = await SharedPreferences.getInstance();
    ServiceConfig.currencyLocale = const Locale('zh', 'TW');
    ServiceConfig.perCurrencyNumberFormatCache.clear();
    setNumberFormatCache();
  });

  test(
    'TWD uses integers without changing foreign amounts or stored fractions',
    () async {
      expect(resolveDecimalDigits(null), 0);
      expect(getCurrencyValueString(1234.0), '1,234');
      expect(tryParseCurrencyString('12.75'), 12.75);
      expect(resolveDecimalDigits(null, currencyCode: 'TWD'), 0);
      expect(resolveDecimalDigits(3, currencyCode: 'TWD'), 3);
      expect(resolveDecimalDigits(null, currencyCode: 'USD'), 2);
      expect(formatCurrencyAmount(12.34, 'USD'), contains('12.34'));
      await ServiceConfig.sharedPreferences!.setString(
        PreferencesKeys.defaultCurrency,
        'EUR',
      );
      expect(resolveDecimalDigits(null), 2);
      expect(resolveDecimalDigits(null, currencyCode: 'TWD'), 0);
    },
  );

  test(
    'CSV stickers survive a database round trip and respect customizations',
    () async {
      final paths = <String>{};
      for (final name
          in '外食與點心 飲品 食材與雜貨 交通 旅遊 房租 水電與通訊 日常購物 服飾美容 數位與電子 醫療保健 運動 休閒社交 禮品 捐贈 教育 辦公 投資 買賣 退款 薪水 獎金 股息 其他收入 其他'
              .split(' ')) {
        final original = CsvCategoryStyle.create(name, CategoryType.expense);
        final c = Category.fromMap(original.toMap());
        final path = CsvCategoryStyle.stickerFor(
          c.name,
          c.icon,
          c.color,
          c.iconEmoji,
        );
        expect(path, isNotNull, reason: name);
        expect((await rootBundle.load(path!)).lengthInBytes, greaterThan(0));
        paths.add(path);
        expect(
          CsvCategoryStyle.stickerFor(name, c.icon, Colors.black, null),
          isNull,
        );
        expect(
          CsvCategoryStyle.stickerFor(name, Icons.ac_unit, c.color, null),
          isNull,
        );
        expect(
          CsvCategoryStyle.stickerFor(name, c.icon, c.color, '🌸'),
          isNull,
        );
      }
      expect(paths, hasLength(25));
    },
  );

  testWidgets(
    'TWD keypad hides the separator, foreign currency still accepts fractions',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      for (final currency in ['TWD', 'USD']) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InAppKeyboard(
                controller: controller,
                currencyCode: currency,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(getDecimalSeparator()),
          currency == 'TWD' ? findsNothing : findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  test('month end clamps to February and resumes in March', () {
    final dates = calculateMonthCycle(DateTime(2024, 2, 29), 31);
    expect(dates.first, DateTime(2024, 2, 29));
    expect(dates.last.day, 30);
    expect(dates.last.month, 3);
  });

  testWidgets('home actions stay in the app bar and the title opens months', (
    tester,
  ) async {
    final controller = _PeriodController()..header = 'May 2024';
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              TabRecordsAppBar(
                controller: controller,
                simplifyAppBar: true,
                isAppBarExpanded: true,
                profileName: '',
                onProfileTapped: () {},
                onDatePickerPressed: () => opened++,
                onSearchPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('May 2024'));
    expect(opened, 1);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byIcon(Icons.tune), findsOneWidget);
  });

  test('controller shows months, years and ranges', () async {
    final controller = _PeriodController();
    await controller.showMonth(DateTime(2023, 2));
    expect(controller.customIntervalFrom, DateTime(2023, 2));
    expect(controller.customIntervalTo!.day, 28);
    expect(controller.isCurrentMonth, isFalse);
    expect(controller.refreshes, 1);
    await controller.shiftInterval(1);
    expect(controller.customIntervalFrom, DateTime(2023, 3));
    await controller.showYear(2022);
    expect(controller.customIntervalTo!.year, 2022);
    expect(controller.activePeriod, HomepageTimeInterval.CurrentYear);
    await controller.showRange(DateTime(2023), DateTime(2024));
    expect(controller.canShiftForward(), isFalse);
    await controller.showMonth(DateTime.now());
    expect(controller.isCurrentMonth, isTrue);
    await controller.resetHomepageInterval();
    expect(controller.canShiftBack(), isTrue);
    expect(controller.isCurrentMonth, isTrue);
  });

  group('period panel', () {
    final food = Category('Food', categoryType: CategoryType.expense);
    final loads = <(DateTime, DateTime)>[];

    Future<List<PeriodChoice>> pump(
      WidgetTester tester, {
      DateTime? selected,
    }) async {
      final chosen = <PeriodChoice>[];
      loads.clear();
      await tester.binding.setSurfaceSize(const Size(360, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PeriodPanel(
              selected: selected ?? DateTime(2024, 5),
              onChosen: chosen.add,
              loadLedger: (from, to) async {
                loads.add((from, to));
                return Ledger([
                  Record(-1200, 'a', food, DateTime.utc(2024, 5, 3)),
                  Record(-300, 'b', food, DateTime.utc(2024, 5, 4)),
                ], const {});
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return chosen;
    }

    testWidgets('offers every month with its spending', (tester) async {
      final chosen = await pump(tester);
      for (final month in ['Jan', 'Jun', 'Dec']) {
        expect(find.text(month), findsOneWidget);
      }
      expect(find.text('1,500'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(find.text('2023'), findsOneWidget);
      await tester.tap(find.text('Feb'));
      expect((chosen.single as MonthChoice).month, DateTime(2023, 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows ten years a page, however many there are', (
      tester,
    ) async {
      final chosen = await pump(tester);
      await tester.tap(find.text('2024'));
      await tester.pumpAndSettle();
      expect(find.text('2020 – 2029'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byIcon(Icons.chevron_left));
        await tester.pumpAndSettle();
      }
      expect(find.text('1990 – 1999'), findsOneWidget);
      await tester.tap(find.text('1996'));
      await tester.pumpAndSettle();
      expect(find.text('Jan'), findsOneWidget);
      expect(chosen, isEmpty);
      await tester.tap(find.textContaining('All of'));
      expect((chosen.single as YearChoice).year, 1996);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reads each year from the database only once', (tester) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(loads, hasLength(2));
    });
  });

  testWidgets('summary handles small displays, overspending and collapse', (
    tester,
  ) async {
    final food = CsvCategoryStyle.create('飲品', CategoryType.expense);
    final salary = CsvCategoryStyle.create('薪水', CategoryType.income);
    for (final brightness in Brightness.values) {
      for (final size in [192.0, 129.0, 66.0]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
                child: SizedBox(
                  width: 320,
                  height: size,
                  child: DaysSummaryBox(
                    [
                      Record(-120, 'Tea', food, DateTime.utc(2026)),
                      Record(50, 'Pay', salary, DateTime.utc(2026)),
                    ],
                    walletLabel: '',
                    walletBalanceString: '',
                    showWalletRow: false,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text('-70'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
