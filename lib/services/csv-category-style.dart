import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';

/// Local styling for common CSV category names. Names and types stay intact.
class CsvCategoryStyle {
  static final _styles = {
    for (final (icon, color, aliases) in <(IconData, MaterialColor, String)>[
      (
        FontAwesomeIcons.car.data,
        Colors.blue,
        '交通|通勤|transport|transportation',
      ),
      (FontAwesomeIcons.pills.data, Colors.teal, '健康|保健|health|wellness'),
      (
        FontAwesomeIcons.stethoscope.data,
        Colors.red,
        '醫療保健|醫療|看診|medical|healthcare',
      ),
      (FontAwesomeIcons.breadSlice.data, Colors.amber, '早餐|breakfast'),
      (
        FontAwesomeIcons.burger.data,
        Colors.orange,
        '外食與點心|午餐|餐飲|餐費|外食|lunch|food',
      ),
      (FontAwesomeIcons.drumstickBite.data, Colors.deepOrange, '晚餐|dinner'),
      (FontAwesomeIcons.cookie.data, Colors.brown, '點心|零食|甜點|snacks|dessert'),
      (FontAwesomeIcons.mugSaucer.data, Colors.cyan, '飲品|飲料|咖啡|drinks|coffee'),
      (
        FontAwesomeIcons.basketShopping.data,
        Colors.lightGreen,
        '食材與雜貨|食品購物|食品|食材|groceries',
      ),
      (
        FontAwesomeIcons.masksTheater.data,
        Colors.deepPurple,
        '休閒社交|娛樂|entertainment',
      ),
      (FontAwesomeIcons.house.data, Colors.indigo, '房租|租金|住房|rent|housing'),
      (FontAwesomeIcons.plug.data, Colors.lightBlue, '水電與通訊|水電費|水電|utilities'),
      (
        FontAwesomeIcons.piggyBank.data,
        Colors.indigo,
        '投資|理財|investment|investments',
      ),
      (FontAwesomeIcons.coins.data, Colors.green, '股息|配息|dividend|dividends'),
      (FontAwesomeIcons.wallet.data, Colors.green, '薪水|薪資|工資|salary|wages'),
      (FontAwesomeIcons.moneyBillWave.data, Colors.lime, '獎金|紅利|bonus'),
      (
        FontAwesomeIcons.handHoldingHand.data,
        Colors.pink,
        '捐贈|捐款|donation|charity',
      ),
      (
        FontAwesomeIcons.graduationCap.data,
        Colors.indigo,
        '教育|學費|education|tuition',
      ),
      (
        FontAwesomeIcons.desktop.data,
        Colors.indigo,
        '數位與電子|數位|3c|電子產品|electronics|digital',
      ),
      (FontAwesomeIcons.suitcase.data, Colors.cyan, '旅行|旅遊|travel'),
      (FontAwesomeIcons.soap.data, Colors.teal, '日用品|生活用品|household supplies'),
      (FontAwesomeIcons.shirt.data, Colors.purple, '服飾美容|服裝|衣服|clothing'),
      (FontAwesomeIcons.solidHandshake.data, Colors.pink, '社交|聚餐|social'),
      (FontAwesomeIcons.gift.data, Colors.pink, '禮品|禮物|gift|gifts'),
      (FontAwesomeIcons.sprayCanSparkles.data, Colors.purple, '美容|美妝|beauty'),
      (FontAwesomeIcons.tag.data, Colors.orange, '買賣|resale'),
      (
        FontAwesomeIcons.bagShopping.data,
        Colors.deepOrange,
        '日常購物|購物|shopping',
      ),
      (
        FontAwesomeIcons.buildingColumns.data,
        Colors.blueGrey,
        '辦公|辦公用品|office',
      ),
      (Icons.swap_horiz, Colors.teal, '退款|退費|refund|refunds'),
      (
        FontAwesomeIcons.dumbbell.data,
        Colors.deepPurple,
        '運動|健身|sports|fitness',
      ),
      (FontAwesomeIcons.phone.data, Colors.blue, '電話費|通訊費|phone bill'),
      (FontAwesomeIcons.receipt.data, Colors.blueGrey, '其他|miscellaneous'),
      (
        FontAwesomeIcons.handHoldingDollar.data,
        Colors.green,
        '其他收入|收入|other income|income',
      ),
    ])
      for (final alias in aliases.split('|')) alias: (icon, color),
  };

  static final _stickers = <IconData, String>{
    FontAwesomeIcons.breadSlice.data: 'toast',
    FontAwesomeIcons.drumstickBite.data: 'plate',
    FontAwesomeIcons.burger.data: 'bento',
    FontAwesomeIcons.mugSaucer.data: 'tea',
    FontAwesomeIcons.basketShopping.data: 'groceries',
    FontAwesomeIcons.car.data: 'car',
    FontAwesomeIcons.suitcase.data: 'travel',
    FontAwesomeIcons.house.data: 'rent',
    FontAwesomeIcons.plug.data: 'utilities',
    FontAwesomeIcons.bagShopping.data: 'shopping',
    FontAwesomeIcons.shirt.data: 'beauty',
    FontAwesomeIcons.desktop.data: 'digital',
    FontAwesomeIcons.stethoscope.data: 'medical',
    FontAwesomeIcons.dumbbell.data: 'sports',
    FontAwesomeIcons.masksTheater.data: 'leisure',
    FontAwesomeIcons.gift.data: 'gift',
    FontAwesomeIcons.handHoldingHand.data: 'donation',
    FontAwesomeIcons.graduationCap.data: 'education',
    FontAwesomeIcons.buildingColumns.data: 'office',
    FontAwesomeIcons.piggyBank.data: 'invest',
    FontAwesomeIcons.tag.data: 'resale',
    Icons.swap_horiz: 'refund',
    FontAwesomeIcons.wallet.data: 'salary',
    FontAwesomeIcons.moneyBillWave.data: 'bonus',
    FontAwesomeIcons.coins.data: 'dividend',
    FontAwesomeIcons.handHoldingDollar.data: 'income',
    FontAwesomeIcons.receipt.data: 'misc',
  };

  /// Match the saved CSV default, including its original color. Never rewrite
  /// category data or override a manually selected icon, emoji or tint.
  static String? stickerFor(
    String? name,
    IconData? icon,
    Color? color,
    String? emoji,
  ) {
    if (name == null || emoji != null) return null;
    final style = _styles[name.trim().toLowerCase()];
    if (style == null ||
        icon?.codePoint != style.$1.codePoint ||
        color?.toARGB32() != style.$2.shade200.toARGB32())
      return null;
    final asset = _stickers[style.$1];
    return asset == null ? null : 'assets/images/journal_$asset.png';
  }

  static Category create(String name, CategoryType type) {
    final (icon, color) =
        _styles[name.trim().toLowerCase()] ??
        switch (type) {
          CategoryType.income => (
            FontAwesomeIcons.moneyBill.data,
            Colors.green,
          ),
          CategoryType.expense => (
            FontAwesomeIcons.receipt.data,
            Colors.blueGrey,
          ),
        };
    return Category(
      name,
      categoryType: type,
      iconCodePoint: icon.codePoint,
      color: color.shade200,
    );
  }
}
