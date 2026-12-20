import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/services/csv-category-style.dart';
import 'package:piggybank/services/database/sqlite-database.dart';
import 'package:piggybank/services/database/sqlite-migration-service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  const local = ['房屋支出', '交通工具支出', '食品支出', '薪資'];
  const english = ['House', 'Transport', 'Food', 'Salary'];

  Future<Database> open(
    String path,
    int version, {
    bool verified = true,
  }) async {
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: version,
        onCreate: SqliteMigrationService.onCreate,
        onUpgrade: (db, old, next) => SqliteMigrationService.onUpgrade(
          db,
          old,
          next,
          hasVerifiedSnapshot: verified,
        ),
      ),
    );
    addTearDown(() async {
      if (db.isOpen) await db.close();
    });
    return db;
  }

  Future<String> seed([List<String> names = local]) async {
    final dir = await Directory.systemTemp.createTemp('astra_defaults_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/ledger.db';
    final db = await open(path, 38);
    final icons = [
      FontAwesomeIcons.house,
      FontAwesomeIcons.bus,
      FontAwesomeIcons.burger,
      FontAwesomeIcons.wallet,
    ];
    for (final (index, name) in names.indexed) {
      await db.insert(
        'categories',
        Category(
          name,
          categoryType: index == 3 ? CategoryType.income : CategoryType.expense,
          color: Category.colors[index],
          iconCodePoint: icons[index].codePoint,
        ).toMap(),
      );
    }
    await db.close();
    return path;
  }

  Future<List<Object?>> names(Database db) async => (await db.query(
    'categories',
    orderBy: 'rowid',
  )).map((row) => row['name']).toList();

  test(
    'fresh database keeps its profile and wallet without sample categories',
    () async {
      final db = await open(inMemoryDatabasePath, SqliteDatabase.version);
      expect(await names(db), isEmpty);
      expect(await db.query('profiles'), hasLength(1));
      expect(await db.query('wallets'), hasLength(1));
    },
  );

  for (final defaults in [local, english]) {
    test(
      'v38 cleans unused ${defaults.first} set only once and preserves CSV styles',
      () async {
        final path = await seed(defaults);
        final old = await open(path, 38);
        for (final name in ['房租', '交通', '外食與點心', '薪水']) {
          await old.insert(
            'categories',
            CsvCategoryStyle.create(
              name,
              name == '薪水' ? CategoryType.income : CategoryType.expense,
            ).toMap(),
          );
        }
        final imported = await old.query(
          'categories',
          where: 'rowid > 4',
          orderBy: 'rowid',
        );
        final original = (await old.query(
          'categories',
          where: 'rowid = 1',
        )).single;
        await old.close();
        final snapshot = await SqliteDatabase.createPreMigrationSnapshot(
          path,
          38,
        );
        expect(snapshot, isNotNull);
        final db = await open(path, SqliteDatabase.version);
        expect(await db.query('categories', orderBy: 'rowid'), imported);
        await db.insert('categories', {'rowid': 1, ...original});
        await db.close();
        expect(
          await names(await open(path, SqliteDatabase.version)),
          contains(defaults.first),
        );
      },
    );
  }

  test('records across profiles, schedules and archived budgets protect categories', () async {
    final path = await seed();
    final db = await open(path, 38);
    await db.insert('records', {
      'id': 'r',
      'profile_id': 42,
      'category_name': local[0],
      'category_type': 0,
      'value': 0,
    });
    await db.update('categories', {'last_used': null, 'record_count': 0});
    await db.insert('recurrent_record_patterns', {
      'id': 'p',
      'category_name': local[1],
      'category_type': 0,
    });
    await db.insert('budgets', {
      'name': 'test',
      'target_amount': 1,
      'budget_type': 0,
      'start_date': 0,
      'is_archived': 1,
      'category_names': '["食品支出"]',
    });
    await db.close();
    final upgraded = await open(path, 39);
    expect(await names(upgraded), local.take(3).toList());
    for (final table in ['records', 'recurrent_record_patterns', 'budgets']) {
      expect(await upgraded.query(table), hasLength(1));
    }
  });

  for (final field in <String, Object>{
    'color': '255:0:0:0',
    'icon': 1,
    'icon_emoji': '🌻',
    'sort_order': 2,
    'is_archived': 1,
    'last_used': 123,
    'record_count': 1,
  }.entries) {
    test('keeps categories with a changed ${field.key}', () async {
      final path = await seed();
      final db = await open(path, 38);
      await db.update('categories', {field.key: field.value});
      await db.close();
      expect(await names(await open(path, 39)), local);
    });
  }

  test('missing verified copy skips cleanup', () async {
    final path = await seed();
    expect(await names(await open(path, 39, verified: false)), local);
  });

  test('malformed budget references prevent removal', () async {
    final path = await seed();
    final db = await open(path, 38);
    await db.insert('budgets', {
      'name': 'test',
      'target_amount': 1,
      'budget_type': 0,
      'start_date': 0,
      'category_names': 'invalid',
    });
    await db.close();
    expect(await names(await open(path, 39)), local);
  });

  test('a failed deletion rolls the entire upgrade back', () async {
    final path = await seed();
    final db = await open(path, 38);
    await db.execute(
      "CREATE TRIGGER stop BEFORE DELETE ON categories WHEN OLD.rowid=3 BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await db.close();
    await expectLater(open(path, 39), throwsA(isA<DatabaseException>()));
    expect(await names(await open(path, 38)), local);
  });
}
