import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/services/csv-category-style.dart';
import 'package:piggybank/services/sticker-catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every sticker in the catalog has a picture, and the reverse', () {
    for (final id in StickerCatalog.ids) {
      expect(File(StickerCatalog.assetFor(id)).existsSync(), isTrue,
          reason: id);
    }
    expect(
      StickerCatalog.groups.expand((group) => group.$2).length,
      StickerCatalog.ids.length,
      reason: 'a sticker is listed twice',
    );
    expect(StickerCatalog.groupLabels.length, StickerCatalog.groups.length);
    for (final id in StickerCatalog.ids) {
      expect(StickerCatalog.nameFor(id, chinese: true), isNot(id));
    }
  });

  test('suggests fitting stickers that exist', () {
    expect(StickerCatalog.suggestionsFor('衣服'), contains('tshirt'));
    expect(StickerCatalog.suggestionsFor('ChatGPT 訂閱').first, startsWith('ai'));
    expect(StickerCatalog.suggestionsFor('早餐'), isNotEmpty);
    // "ai" is a word of its own, not a part of "train".
    expect(StickerCatalog.suggestionsFor('hair'), isNot(contains('ai')));
    for (final name in ['衣服', '捷運', '電影', '房租', '薪水', '保險', '貓']) {
      expect(StickerCatalog.ids, containsAll(StickerCatalog.suggestionsFor(name)),
          reason: name);
    }
  });

  test('meals have a picture, from an import or by name', () {
    for (final (name, id) in [('早餐', 'toast'), ('晚餐', 'plate')]) {
      final imported = CsvCategoryStyle.create(name, CategoryType.expense);
      expect(
        CsvCategoryStyle.stickerFor(
            name, imported.icon, imported.color, imported.iconEmoji),
        StickerCatalog.assetFor(id),
      );
      expect(StickerCatalog.suggestionsFor(name).first, id);
    }
  });

  test('reads what it writes and tolerates unknown values', () {
    expect(StickerCatalog.parseSticker(StickerCatalog.stickerValue('tea')), 'tea');
    expect(StickerCatalog.parseSticker('sticker:from_the_future'), 'misc');
    expect(StickerCatalog.parseSticker('🍜'), isNull);
    expect(StickerCatalog.parseBadge(StickerCatalog.badgeValue(2, '貓'))!.text, '貓');
    expect(StickerCatalog.parseBadge('badge:99:A')!.color,
        StickerCatalog.badgeColors.last);
    expect(StickerCatalog.parseBadge('badge:broken'), isNull);
    // A name without a match still gets a picture.
    expect(StickerCatalog.defaultFor('qzx'), startsWith('badge:'));
    expect(StickerCatalog.defaultFor(''), 'sticker:misc');
  });
}
