import 'dart:io';

import 'package:flutter/material.dart';
import 'package:piggybank/categories/categories-tab-page-edit.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/guide/guide-page.dart';
import 'package:piggybank/helpers/alert-dialog-builder.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/main.dart';
import 'package:piggybank/profiles/profiles-page.dart';
import 'package:piggybank/recurrent_record_patterns/patterns-page-view.dart';
import 'package:piggybank/services/backup-service.dart';
import 'package:piggybank/services/database/database-interface.dart';
import 'package:piggybank/services/home-widget-service.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/backup-page.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:piggybank/settings/constants/preferences-options.dart';
import 'package:piggybank/settings/customization-page.dart';
import 'package:piggybank/settings/home-widgets-page.dart';
import 'package:piggybank/settings/preferences-utils.dart';
import 'package:piggybank/settings/settings-item.dart';
import 'package:piggybank/tags/tags-page-view.dart';
import 'package:piggybank/wallets/wallets-tab-page.dart';
import 'package:url_launcher/url_launcher.dart';

import 'csv_import/csv_import_page.dart';
import 'currencies-page.dart';

// look here for how to store settings
//https://flutter.dev/docs/cookbook/persistence/key-value
//https://pub.dev/packages/shared_preferences

class TabSettings extends StatelessWidget {
  static final _logger = Logger.withClass(TabSettings);

  final DatabaseInterface database = ServiceConfig.database;

  deleteAllData(BuildContext context) async {
    AlertDialogBuilder premiumDialog =
        AlertDialogBuilder("Critical action".i18n)
            .addSubtitle("Do you really want to delete all the data?".i18n)
            .addTrueButtonName("Yes".i18n)
            .addFalseButtonName("No".i18n);
    var ok = await showDialog(
        context: context,
        builder: (BuildContext context) {
          return premiumDialog.build(context);
        });
    if (ok == true && context.mounted) {
      await database.deleteDatabase();
      try {
        await BackupService.clearRestorePoints();
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not remove all restore points.'.i18n)),
          );
        }
        return;
      }
      if (!context.mounted) return;
      AlertDialogBuilder resultDialog =
          AlertDialogBuilder("Data is deleted".i18n)
              .addSubtitle("All the data has been deleted".i18n)
              .addTrueButtonName("OK");
      await showDialog(
          context: context,
          builder: (BuildContext context) {
            return resultDialog.build(context);
          });
    }
  }

  Future<void> _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  void _showAbout(BuildContext context) => showAboutDialog(
        context: context,
        applicationName: 'Astra Ledger',
        applicationVersion: ServiceConfig.version,
        applicationLegalese:
            'Based on Oinkoin by Emanuele Viglianisi and contributors. GPL-3.0.',
        children: [
          const SizedBox(height: 12),
          TextButton(
            onPressed: () =>
                _launchURL(context, 'https://github.com/emavgl/oinkoin'),
            child: const Text('github.com/emavgl/oinkoin'),
          ),
        ],
      );

  Future<void> _launchURL(BuildContext context, String url) async {
    _logger.info('Attempting to launch URL: $url');

    try {
      // On Linux, url_launcher is unreliable, so we use xdg-open directly
      if (Platform.isLinux) {
        _logger.debug('Using xdg-open for Linux');
        try {
          final result = await Process.run('xdg-open', [url]);
          if (result.exitCode == 0) {
            _logger.info('URL opened successfully with xdg-open: $url');
          } else {
            _logger.error('xdg-open failed with exit code: ${result.exitCode}');
            _logger.error('stderr: ${result.stderr}');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Could not open link. Error: ${result.stderr}'),
                  duration: Duration(seconds: 5),
                ),
              );
            }
          }
        } catch (e) {
          _logger.error('Failed to run xdg-open: $e');
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                    'Could not open link. Make sure xdg-utils is installed.'),
                duration: Duration(seconds: 5),
              ),
            );
          }
        }
      } else {
        // On other platforms, use url_launcher
        final uri = Uri.parse(url);
        final mode = (Platform.isWindows || Platform.isMacOS)
            ? LaunchMode.externalApplication
            : LaunchMode.platformDefault;

        if (await canLaunchUrl(uri)) {
          final success = await launchUrl(uri, mode: mode);
          if (!success) {
            _logger.error('launchUrl returned false for: $url');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Could not open link'),
                  duration: Duration(seconds: 3),
                ),
              );
            }
          } else {
            _logger.info('URL launched successfully: $url');
          }
        } else {
          _logger.error('canLaunchUrl returned false for: $url');
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('No app available to open this link'),
                duration: Duration(seconds: 3),
              ),
            );
          }
        }
      }
    } catch (e, stackTrace) {
      _logger.handle(e, stackTrace, 'Error launching URL: $url');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error opening link: ${e.toString()}'),
            duration: Duration(seconds: 5),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Settings'.i18n)),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        children: <Widget>[
          SettingsGroup(
            children: [
              SettingsItem(
                icon: const Icon(Icons.school_outlined),
                title: 'Tutorial'.i18n,
                subtitle: 'How to use each feature'.i18n,
                onPressed: () => _open(context, const GuidePage()),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Records'.i18n,
            children: [
              SettingsItem(
                icon: const Icon(Icons.category_outlined),
                title: 'Categories'.i18n,
                onPressed: () => _open(context, TabCategories()),
              ),
              SettingsItem(
                icon: const Icon(Icons.repeat),
                title: 'Recurrent Records'.i18n,
                subtitle: "View or delete recurrent records".i18n,
                onPressed: () => _open(context, PatternsPageView()),
              ),
              SettingsItem(
                icon: const Icon(Icons.tag),
                title: 'Tags'.i18n,
                onPressed: () => _open(context, TagsPageView()),
              ),
              SettingsItem(
                icon: const Icon(Icons.currency_exchange),
                title: 'Currencies'.i18n,
                subtitle: "Manage your currencies and conversion rates".i18n,
                onPressed: () => _open(context, CurrenciesPage()),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: ServiceConfig.walletsEnabledNotifier,
                builder: (context, enabled, _) => !enabled
                    ? const SizedBox.shrink()
                    : SettingsItem(
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        title: 'Wallets'.i18n,
                        onPressed: () => _open(context, WalletsTabPage()),
                      ),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Appearance'.i18n,
            children: [
              const _ThemeStylePicker(),
              SettingsItem(
                icon: const Icon(Icons.tune),
                title: 'Customization'.i18n,
                subtitle: "Visual settings and more".i18n,
                onPressed: () => _open(context, CustomizationPage()),
              ),
              if (HomeWidgetService.isSupported)
                SettingsItem(
                  icon: const Icon(Icons.widgets_outlined),
                  title: 'Home screen widgets'.i18n,
                  onPressed: () => _open(context, const HomeWidgetsPage()),
                ),
            ],
          ),
          SettingsGroup(
            title: 'Data'.i18n,
            children: [
              SettingsItem(
                icon: const Icon(Icons.save_outlined),
                title: 'Backup'.i18n,
                subtitle: "Automatic backup and restore".i18n,
                onPressed: () => _open(context, BackupPage()),
              ),
              SettingsItem(
                icon: const Icon(Icons.file_upload_outlined),
                title: 'Import from CSV'.i18n,
                subtitle: "Import records from a CSV file or clipboard".i18n,
                onPressed: () => _open(context, const CsvImportPage()),
              ),
              SettingsItem(
                icon: const Icon(Icons.people_outline),
                title: 'Profiles'.i18n,
                onPressed: () => _open(context, const ProfilesPage()),
              ),
              SettingsItem(
                icon: const Icon(Icons.delete_outline),
                title: 'Delete all the data'.i18n,
                onPressed: () => deleteAllData(context),
              ),
            ],
          ),
          SettingsGroup(
            children: [
              SettingsItem(
                icon: const Icon(Icons.info_outline),
                title: 'Info'.i18n,
                onPressed: () => _showAbout(context),
              ),
              SettingsItem(
                icon: const Icon(Icons.receipt_long_outlined),
                title: 'Logs'.i18n,
                subtitle: "Got problems? Check out the logs".i18n,
                onPressed: () => _open(context, const LogScreen()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Light, dark, black or following the system, applied at once.
class _ThemeStylePicker extends StatefulWidget {
  const _ThemeStylePicker();

  @override
  State<_ThemeStylePicker> createState() => _ThemeStylePickerState();
}

class _ThemeStylePickerState extends State<_ThemeStylePicker> {
  final _prefs = ServiceConfig.sharedPreferences!;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: SegmentedPill<int>(
      options: {
        for (final MapEntry(:key, :value)
            in PreferencesOptions.themeStyleDropdown.entries)
          value: key,
      },
      selected: PreferencesUtils.getOrDefault<int>(
        _prefs,
        PreferencesKeys.themeMode,
      )!,
      onSelected: (mode) async {
        await _prefs.setInt(PreferencesKeys.themeMode, mode);
        if (mounted) setState(() {});
        await MyApp.reloadTheme();
      },
    ),
  );
}
