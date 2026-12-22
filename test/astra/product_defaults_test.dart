import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/services/product-defaults.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SharedPreferences> apply(
    Map<String, Object> existing, {
    int wallets = 1,
    List<String?> currencies = const [null],
  }) async {
    SharedPreferences.setMockInitialValues(existing);
    final prefs = await SharedPreferences.getInstance();
    await ProductDefaults.applyTo(
      prefs,
      activeWallets: wallets,
      walletCurrencies: currencies,
      usesTransfers: false,
    );
    return prefs;
  }

  test('a new install uses New Taiwan dollars without wallets', () async {
    final prefs = await apply({});
    expect(prefs.getString(PreferencesKeys.defaultCurrency), 'TWD');
    expect(prefs.getBool(PreferencesKeys.walletsEnabled), isFalse);
  });

  test('existing choices, foreign wallets and several wallets stay', () async {
    var prefs = await apply({
      PreferencesKeys.defaultCurrency: 'EUR',
      PreferencesKeys.walletsEnabled: true,
    });
    expect(prefs.getString(PreferencesKeys.defaultCurrency), 'EUR');
    expect(prefs.getBool(PreferencesKeys.walletsEnabled), isTrue);
    expect(prefs.containsKey(PreferencesKeys.currencySymbolPosition), isFalse);

    prefs = await apply({}, wallets: 2, currencies: ['USD', null]);
    expect(prefs.containsKey(PreferencesKeys.defaultCurrency), isFalse);
    expect(prefs.getBool(PreferencesKeys.walletsEnabled), isTrue);
  });
}
