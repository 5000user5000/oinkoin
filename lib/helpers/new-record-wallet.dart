import 'package:piggybank/models/wallet.dart';
import 'package:piggybank/services/database/database-interface.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:piggybank/settings/preferences-utils.dart';

/// The wallet a new record starts with while the wallets feature is on.
///
/// Order: the last used wallet when remembering is enabled, the predefined
/// one, the only visible one, the default one. Hidden wallets are skipped, so
/// a record never silently lands on one while a visible wallet exists.
Future<Wallet?> initialWalletForNewRecord(
  DatabaseInterface database,
  List<Wallet> visibleWallets,
) async {
  final profileId = ProfileService.instance.activeProfileId;
  final prefs = ServiceConfig.sharedPreferences;
  final rememberLastUsed =
      prefs != null &&
      PreferencesUtils.getOrDefault<bool>(
        prefs,
        PreferencesKeys.rememberLastUsedWallet,
      )!;
  if (rememberLastUsed && profileId != null) {
    final lastUsedId = prefs.getInt(
      PreferencesKeys.lastUsedWalletId(profileId),
    );
    if (lastUsedId != null) {
      final lastUsed = await database.getWalletById(lastUsedId);
      if (lastUsed != null && !lastUsed.isHidden && !lastUsed.isArchived) {
        return lastUsed;
      }
    }
  }

  final predefined = await database.getPredefinedWalletForProfile(profileId);
  if (predefined != null && !predefined.isHidden) return predefined;
  if (visibleWallets.length == 1) return visibleWallets.first;
  final defaultWallet = await database.getDefaultWalletForProfile(profileId);
  if (defaultWallet != null && !defaultWallet.isHidden) return defaultWallet;
  if (visibleWallets.isNotEmpty) return visibleWallets.first;
  // Every wallet is hidden: keep the user's configured preference.
  return predefined ?? defaultWallet;
}
