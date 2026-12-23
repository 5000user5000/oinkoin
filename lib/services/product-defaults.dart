import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// First-run choices of Astra Ledger. They are written as normal preferences,
/// once, and only where the user has not decided yet: an upgrade never changes
/// how existing amounts read.
class ProductDefaults {
  static final _logger = Logger.withContext('ProductDefaults');

  static const currency = 'TWD';
  static const _applied = 'astraDefaultsApplied';

  static Future<void> apply(SharedPreferences prefs) async {
    if (prefs.getBool(_applied) ?? false) return;
    try {
      final wallets = await ServiceConfig.database.getAllWallets();
      final records = await ServiceConfig.database.getAllRecords();
      // Before the rest: without the tour a new user would only see an empty
      // page. Anyone with records already knows the app.
      if (records.isEmpty) {
        await prefs.setBool(PreferencesKeys.tourPending, true);
      }
      await applyTo(
        prefs,
        activeWallets: wallets.where((w) => !w.isArchived).length,
        walletCurrencies: wallets.map((w) => w.currency),
        usesTransfers: records.any((r) => r?.isTransfer ?? false),
      );
    } catch (e, st) {
      // The app works without them; try again on the next start.
      _logger.handle(e, st, 'Could not apply the first-run defaults');
    }
  }

  static Future<void> applyTo(
    SharedPreferences prefs, {
    required int activeWallets,
    required Iterable<String?> walletCurrencies,
    required bool usesTransfers,
  }) async {
    final foreign = walletCurrencies.any(
      (c) => c != null && c.isNotEmpty && c != currency,
    );
    if (!foreign && !prefs.containsKey(PreferencesKeys.defaultCurrency)) {
      await prefs.setString(PreferencesKeys.defaultCurrency, currency);
      // "NT$120": the symbol on the left, without a space.
      if (!prefs.containsKey(PreferencesKeys.currencySymbolPosition)) {
        await prefs.setInt(PreferencesKeys.currencySymbolPosition, 1);
      }
      if (!prefs.containsKey(PreferencesKeys.currencySymbolSpacing)) {
        await prefs.setInt(PreferencesKeys.currencySymbolSpacing, 1);
      }
    }
    // Wallets stay visible for those who use them.
    if (!prefs.containsKey(PreferencesKeys.walletsEnabled)) {
      await prefs.setBool(
        PreferencesKeys.walletsEnabled,
        activeWallets > 1 || usesTransfers,
      );
    }
    if (!prefs.containsKey(PreferencesKeys.enableFloatingBottomBar)) {
      await prefs.setBool(PreferencesKeys.enableFloatingBottomBar, false);
    }
    if (!prefs.containsKey(PreferencesKeys.privacyMode)) {
      await prefs.setBool(PreferencesKeys.privacyMode, true);
    }
    await prefs.setBool(_applied, true);
  }
}
