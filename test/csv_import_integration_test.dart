import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:piggybank/models/profile.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/csv_import_mapping.dart';
import 'package:piggybank/models/wallet.dart';
import 'package:piggybank/services/csv_import_service.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'helpers/test_database.dart';

/// Integration tests for CSV import — verifies that parsed CSV data is
/// correctly inserted into the database with duplicate handling via
/// [CsvImportService.importRecords].
void main() {
  late Database sql;
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tz.initializeTimeZones();
    ServiceConfig.localTimezone = 'Europe/Vienna';
  });

  setUp(() async {
    sql = await TestDatabaseHelper.setupTestDatabase();
    await ProfileService.instance.initialize();
  });

  // ---------------------------------------------------------------------------
  // Helper — build records from simple CSV string and a mapping, then import
  // ---------------------------------------------------------------------------
  Future<CsvImportResult> importCsvString(
    String csvContent,
    CsvImportMapping mapping, {
    bool allowRepeat = false,
    int? targetProfileId,
  }) async {
    final parsed = CsvImportService.parseCsv(csvContent);
    return CsvImportService.importRecords(
      parsed.rows,
      mapping,
      database: ServiceConfig.database,
      allowRepeat: allowRepeat,
      targetProfileId: targetProfileId,
    );
  }

  // ---------------------------------------------------------------------------
  // Tests
  // ---------------------------------------------------------------------------

  test('import creates new categories', () async {
    const csv = 'title,amount,date,category\n'
        'Groceries,-45.50,2024-01-15,Food\n'
        'Salary,3000,2024-01-20,Income\n'
        'Transport,-12.00,2024-02-01,Travel';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    await importCsvString(csv, mapping);

    final categories = await ServiceConfig.database.getAllCategories();
    final names = categories.map((c) => c?.name).toSet();
    expect(names, contains('Food'));
    expect(names, contains('Income'));
    expect(names, contains('Travel'));
  });

  test('import skips duplicate categories', () async {
    // Pre-create a category with a unique name not present in default setup
    final existing =
        Category('UniqueTestCat', categoryType: CategoryType.expense);
    await ServiceConfig.database.addCategory(existing);

    const csv = 'title,amount,date,category\n'
        'Test,-50,2024-01-15,UniqueTestCat';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    // Should not throw — duplicates are silently skipped
    await importCsvString(csv, mapping);

    final categories = await ServiceConfig.database.getAllCategories();
    final matchingCats = categories.where((c) => c?.name == 'UniqueTestCat');
    expect(matchingCats.length, 1);
  });

  test(
    'new CSV categories get a matching icon or a colored fallback',
    () async {
      final parsed = CsvImportService.parseCsv(
        '日期,金額,分類\n2025-01-01,-15,交通\n2025-01-02,-10,測試分類'
        '\n2025-01-03,50,薪資',
      );
      final database = ServiceConfig.database;
      await CsvImportService.importRecords(
        parsed.rows,
        CsvImportService.autoMap(parsed.headers),
        database: database,
      );
      final transport = await database.getCategory('交通', CategoryType.expense);
      final fallback = await database.getCategory('測試分類', CategoryType.expense);
      final salary = await database.getCategory('薪資', CategoryType.income);
      expect(transport?.icon, FontAwesomeIcons.car.data);
      expect(salary?.icon, FontAwesomeIcons.wallet.data);
      expect(fallback?.icon, FontAwesomeIcons.receipt.data);
      expect(transport?.color, Colors.blue.shade200);
      expect(salary?.color, Colors.green.shade200);
      expect(fallback?.color, Colors.blueGrey.shade200);
    },
  );

  test('CSV category repair only styles imported placeholders, once', () async {
    final database = ServiceConfig.database;
    for (final category in [
      Category('交通', categoryType: CategoryType.expense),
      Category('餐飲', categoryType: CategoryType.expense, color: Colors.red),
      Category('禮物', categoryType: CategoryType.expense, iconEmoji: '🎁'),
      Category(
        '教育',
        categoryType: CategoryType.expense,
        iconCodePoint: FontAwesomeIcons.film.data.codePoint,
      ),
      Category('手動分類', categoryType: CategoryType.expense),
    ]) {
      await database.addCategory(category);
    }
    const csv =
        '日期,金額,分類\n2025-01-01,-15,交通\n2025-01-02,-10,餐飲'
        '\n2025-01-03,-20,禮物\n2025-01-04,-25,教育\n2025-01-05,-30,交通';
    final parsed = CsvImportService.parseCsv(csv);
    await importCsvString(csv, CsvImportService.autoMap(parsed.headers));
    Future<Category> expense(String name) async =>
        (await database.getCategory(name, CategoryType.expense))!;
    final protected = [
      for (final name in ['餐飲', '禮物', '教育', '手動分類']) await expense(name),
    ];
    final recordsBefore = await sql.query('records', orderBy: 'id');
    expect((await expense('交通')).icon, FontAwesomeIcons.question.data);
    expect(await database.applyCsvCategoryStyles(), 1);
    expect((await expense('交通')).icon, FontAwesomeIcons.car.data);
    for (final category in protected) {
      expect((await expense(category.name!)).toMap(), category.toMap());
    }
    expect(await sql.query('records', orderBy: 'id'), recordsBefore);
    expect(await database.applyCsvCategoryStyles(), 0);
  });

  test(
    'the 25 approved category names display distinct default icons',
    () async {
      const names = [
        '外食與點心',
        '飲品',
        '食材與雜貨',
        '交通',
        '旅遊',
        '房租',
        '水電與通訊',
        '日常購物',
        '服飾美容',
        '數位與電子',
        '醫療保健',
        '運動',
        '休閒社交',
        '禮品',
        '捐贈',
        '教育',
        '辦公',
        '投資',
        '買賣',
        '退款',
        '薪水',
        '獎金',
        '股息',
        '其他收入',
        '其他',
      ];
      final source = [
        '日期,金額,分類',
        for (final name in names) '2025-01-01,-10,$name',
      ].join('\n');
      final parsed = CsvImportService.parseCsv(source);
      final mapping = CsvImportService.autoMap(parsed.headers);
      final preview = CsvImportService.buildPreview(parsed.rows, mapping);
      expect(
        preview.categoryPreviews.map((category) => category.name),
        unorderedEquals(names),
      );
      final icons = preview.categoryPreviews.map((category) => category.icon);
      expect(icons, everyElement(isNotNull));
      expect(icons, isNot(contains(FontAwesomeIcons.question.data)));
      expect(icons.toSet(), hasLength(names.length));
      expect(
        preview.categoryPreviews.map((category) => category.color),
        everyElement(isNotNull),
      );

      expect((await importCsvString(source, mapping)).imported, names.length);
      for (final category in preview.categoryPreviews) {
        final saved = await ServiceConfig.database.getCategory(
          category.name!,
          CategoryType.expense,
        );
        expect(saved?.icon, category.icon);
        expect(saved?.color, category.color);
      }
    },
  );

  test('import inserts records with correct values', () async {
    const csv = 'title,amount,date,category\n'
        'Groceries,-45.50,2024-01-15,Food\n'
        'Salary,3000,2024-01-20,Income';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    await importCsvString(csv, mapping);

    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 2);

    final titles = records.map((r) => r?.title).toSet();
    expect(titles, contains('Groceries'));
    expect(titles, contains('Salary'));

    final values = records.map((r) => r?.value).toSet();
    expect(values, contains(-45.50));
    expect(values, contains(3000.0));
  });

  test('import same CSV twice requires explicit override', () async {
    const csv = 'title,amount,date,category\n'
        'Groceries,-45.50,2024-01-15,Food';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    // First import
    await importCsvString(csv, mapping);
    expect(
        (await ServiceConfig.database.getAllRecords()).length, 1);

    final duplicate = await importCsvString(csv, mapping);
    expect(duplicate.wasAlreadyImported, isTrue);
    expect(duplicate.skippedDuplicates, 1);
    expect(await ServiceConfig.database.getAllRecords(), hasLength(1));

    final repeated = await importCsvString(csv, mapping, allowRepeat: true);
    expect(repeated.imported, 1);
    expect(await ServiceConfig.database.getAllRecords(), hasLength(2));
    expect(await sql.query('csv_import_batches'), hasLength(2));
  });

  test('import assigns records to the default wallet', () async {
    const csv = 'title,amount,date\nTest,50,2024-06-01';
    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
    );

    await importCsvString(csv, mapping);

    final defaultWallet = await ServiceConfig.database.getDefaultWallet();
    expect(defaultWallet, isNotNull);

    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 1);
    expect(records.first!.walletId, defaultWallet!.id);
  });

  test('import handles tags column', () async {
    const csv = 'title,amount,date,category,tags\n'
        'Groceries,-45.50,2024-01-15,Food,food;weekly';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
      tagsColumn: 'tags',
    );

    await importCsvString(csv, mapping);

    final allTags = await ServiceConfig.database.getAllTags();
    expect(allTags, contains('food'));
    expect(allTags, contains('weekly'));
  });

  test('import handles comma-separated tags', () async {
    const csv = 'title,amount,date,tags\n'
        'Test,10,2024-05-01,tag1;tag2;tag3';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      tagsColumn: 'tags',
    );

    await importCsvString(csv, mapping);

    final allTags = await ServiceConfig.database.getAllTags();
    expect(allTags, contains('tag1'));
    expect(allTags, contains('tag2'));
    expect(allTags, contains('tag3'));
  });

  test('import handles description column', () async {
    const csv = 'title,amount,date,description\n'
        'Test,50,2024-06-01,Some note here';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      descriptionColumn: 'description',
    );

    await importCsvString(csv, mapping);

    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 1);
    expect(records.first!.description, 'Some note here');
  });

  test('import with empty CSV does nothing', () async {
    const csv = 'title,amount,date';
    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
    );

    await importCsvString(csv, mapping);

    final records = await ServiceConfig.database.getAllRecords();
    // Should still have 0 records (default test DB has none)
    expect(records.length, 0);
  });

  test('import with missing amount column skips rows', () async {
    const csv = 'title,date,category\n'
        'Test,2024-01-15,Food\n'
        'Another,2024-02-01,Travel';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount', // this column doesn't exist!
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    await importCsvString(csv, mapping);

    // amount column not in CSV → null values → rows skipped
    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 0);
  });

  test('import with mixed valid and invalid rows', () async {
    const csv = 'title,amount,date,category\n'
        'Valid,42,2024-01-15,Food\n'
        'Invalid,not-a-number,2024-01-16,Travel\n'
        'Also Valid,-10,2024-01-17,Food';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    await importCsvString(csv, mapping);

    final records = await ServiceConfig.database.getAllRecords();
    // 2 valid rows, 1 skipped
    expect(records.length, 2);
    final titles = records.map((r) => r?.title).toSet();
    expect(titles, contains('Valid'));
    expect(titles, contains('Also Valid'));
    expect(titles, isNot(contains('Invalid')));
  });

  test('import with semicolon delimited CSV', () async {
    const csv = 'title;amount;date;category\n'
        'Groceries;-45,50;2024-01-15;Food';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
    );

    await importCsvString(csv, mapping);

    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 1);
    expect(records.first!.title, 'Groceries');
    expect(records.first!.value, -45.50);
  });

  test('import uses Uncategorized when category column is not mapped',
      () async {
    const csv = 'title,amount,date\nTest,42,2024-01-15';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
    );

    await importCsvString(csv, mapping);

    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 1);
    expect(records.first!.category!.name, 'Uncategorized');
  });

  test('full flow: parse → autoMap → import → verify', () async {
    const csv = 'Title,Amount,Date,Category,Note,Tags\n'
        'Lunch,-15.50,2024-03-10,Food,Restaurant meal,lunch;food\n'
        'Freelance,2000,2024-03-15,Income,Project payment,work\n'
        'Bus pass,-35,2024-03-01,Transport,Monthly,transport';

    final parsed = CsvImportService.parseCsv(csv);
    final mapping = CsvImportService.autoMap(parsed.headers);

    expect(mapping.titleColumn, 'Title');
    expect(mapping.valueColumn, 'Amount');
    expect(mapping.datetimeColumn, 'Date');
    expect(mapping.categoryColumn, 'Category');
    expect(mapping.descriptionColumn, 'Note');
    expect(mapping.tagsColumn, 'Tags');

    final preview = CsvImportService.buildPreview(parsed.rows, mapping);
    expect(preview.totalParsableRows, 3);
    expect(
        preview.uniqueCategories, containsAll(['Food', 'Income', 'Transport']));
    expect(preview.uniqueTags,
        containsAll(['lunch', 'food', 'work', 'transport']));

    await CsvImportService.importRecords(parsed.rows, mapping,
        database: ServiceConfig.database);

    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 3);

    final allCategories = await ServiceConfig.database.getAllCategories();
    final catNames = allCategories.map((c) => c!.name).toSet();
    expect(catNames, containsAll(['Food', 'Income', 'Transport']));

    final allTags = await ServiceConfig.database.getAllTags();
    expect(allTags, containsAll(['lunch', 'food', 'work', 'transport']));
  });

  test('import with wallet column creates wallets and assigns records',
      () async {
    const csv = 'title,amount,date,wallet\n'
        'Coffee,-5,2024-06-01,Cash\n'
        'Rent,-800,2024-06-01,Bank\n'
        'Groceries,-50,2024-06-02,Cash';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      walletColumn: 'wallet',
    );

    await importCsvString(csv, mapping);

    final wallets = await ServiceConfig.database.getAllWallets();
    final walletNames = wallets.map((w) => w.name).toSet();
    expect(walletNames, contains('Cash'));
    expect(walletNames, contains('Bank'));

    // Records should be assigned to the correct wallets
    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 3);

    final cashWallet = wallets.firstWhere((w) => w.name == 'Cash');
    final bankWallet = wallets.firstWhere((w) => w.name == 'Bank');

    final cashRecords = records.where((r) => r!.walletId == cashWallet.id);
    expect(cashRecords.length, 2); // Coffee + Groceries

    final bankRecords = records.where((r) => r!.walletId == bankWallet.id);
    expect(bankRecords.length, 1); // Rent
  });

  test('import without wallet column assigns records to default wallet',
      () async {
    const csv = 'title,amount,date\nTest,42,2024-06-01';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
    );

    await importCsvString(csv, mapping);

    final defaultWallet = await ServiceConfig.database.getDefaultWallet();
    final records = await ServiceConfig.database.getAllRecords();
    expect(records.length, 1);
    expect(records.first!.walletId, defaultWallet!.id);
  });

  test('import reuses existing wallet by name', () async {
    // Pre-create a wallet
    final wallet = Wallet('MyBank', initialAmount: 100);
    await ServiceConfig.database.addWallet(wallet);

    const csv = 'title,amount,date,wallet\nDeposit,50,2024-06-01,MyBank';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      walletColumn: 'wallet',
    );

    await importCsvString(csv, mapping);

    // Should still have only one "MyBank" wallet
    final wallets = await ServiceConfig.database.getAllWallets();
    final myBankWallets = wallets.where((w) => w.name == 'MyBank');
    expect(myBankWallets.length, 1);
  });

  test(
    'import same CSV twice with wallets leaves the first batch intact',
    () async {
      const csv =
          'title,amount,date,category,wallet\n'
          'Coffee,-5,2024-06-01,Food,Cash\n'
          'Rent,-800,2024-06-01,Housing,Bank\n'
          'Salary,3000,2024-06-05,Income,Bank';

    final mapping = CsvImportMapping(
      titleColumn: 'title',
      valueColumn: 'amount',
      datetimeColumn: 'date',
      categoryColumn: 'category',
      walletColumn: 'wallet',
    );

    // First import
    await importCsvString(csv, mapping);
    expect(
        (await ServiceConfig.database.getAllRecords()).length, 3);

      final repeated = await importCsvString(csv, mapping);
      expect(repeated.skippedDuplicates, 3);
      expect(await ServiceConfig.database.getAllRecords(), hasLength(3));

      // Wallets should not be duplicated (they're deduplicated by name)
      final wallets = await ServiceConfig.database.getAllWallets();
      expect(wallets.where((w) => w.name == 'Cash').length, 1);
      expect(wallets.where((w) => w.name == 'Bank').length, 1);
    },
  );
  test(
    'keeps identical source rows and zero-value expense in their profile',
    () async {
      const csv =
          '\uFEFF日期,收支,分類,備註,金額,錢包\n'
          '2024-01-15,支出,測試,零元,0,現金\n'
          '2024-01-15,支出,測試,相同,-2,現金\n'
          '2024-01-15,支出,測試,相同,-2,現金';
      final parsed = CsvImportService.parseCsv(csv);
      final mapping = CsvImportService.autoMap(parsed.headers);
      final otherProfile = await ServiceConfig.database.addProfile(
        Profile('Other'),
      );

      final one = await importCsvString(csv, mapping);
      final two = await importCsvString(
        csv,
        mapping,
        targetProfileId: otherProfile,
      );
      expect(one.imported, 3);
      expect(two.imported, 3);
      final records = await ServiceConfig.database.getAllRecords(
        profileId: otherProfile,
      );
      expect(records.map((record) => record?.id).toSet(), hasLength(3));
      expect(
        records.where((record) => record?.description == '相同'),
        hasLength(2),
      );
      final zero = records.singleWhere((record) => record?.value == 0);
      expect(zero?.category?.categoryType, CategoryType.expense);

      final receipts = await sql.query(
        'csv_import_batches',
        where: 'profile_id = ?',
        whereArgs: [otherProfile],
      );
      final sourceRows = jsonDecode(
        receipts.single['source_records'] as String,
      ) as Map<String, dynamic>;
      expect(sourceRows.keys.toSet(), records.map((r) => r!.id!).toSet());
      expect(sourceRows.values.toSet(), {1, 2, 3});
    },
  );

  test(
    'rolls back categories, wallets, records, tags and receipt on failure',
    () async {
      await sql.execute("""
      CREATE TRIGGER reject_test_csv BEFORE INSERT ON records
      WHEN NEW.title = 'Reject'
      BEGIN
        SELECT RAISE(ABORT, 'synthetic write failure');
      END
    """);
      const csv =
          'title,amount,date,category,wallet,tags\n'
          'First,-3,2024-06-01,Temporary Category,Temporary Wallet,test-tag\n'
          'Reject,-1,2024-06-02,Temporary Category,Temporary Wallet,';
      final parsed = CsvImportService.parseCsv(csv);
      final mapping = CsvImportService.autoMap(parsed.headers);

      await expectLater(importCsvString(csv, mapping), throwsA(anything));
      expect(await sql.query('records'), isEmpty);
      expect(await sql.query('records_tags'), isEmpty);
      expect(await sql.query('csv_import_batches'), isEmpty);
      expect(
        await ServiceConfig.database.getCategory(
          'Temporary Category',
          CategoryType.expense,
        ),
        isNull,
      );
      expect(
        (await ServiceConfig.database.getAllWallets()).where(
          (wallet) => wallet.name == 'Temporary Wallet',
        ),
        isEmpty,
      );

      await sql.execute('DROP TRIGGER reject_test_csv');
      expect((await importCsvString(csv, mapping)).imported, 2);
    },
  );

  test('concurrent imports of one source commit only one batch', () async {
    const csv = 'title,amount,date,category\nExample,-3,2024-06-01,Food';
    final parsed = CsvImportService.parseCsv(csv);
    final mapping = CsvImportService.autoMap(parsed.headers);
    final results = await Future.wait([
      importCsvString(csv, mapping),
      importCsvString(csv, mapping),
    ]);

    expect(results.map((result) => result.imported), unorderedEquals([0, 1]));
    expect(await sql.query('csv_import_batches'), hasLength(1));
  });
}
