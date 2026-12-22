import 'dart:developer';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' show join;
import 'package:path_provider/path_provider.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/backup-directory-service.dart';
import 'package:piggybank/services/backup-service.dart';
import 'package:piggybank/settings/backup-retention-period.dart';
import 'package:piggybank/settings/backup-restore-dialogs.dart';
import 'package:piggybank/settings/preferences-utils.dart';
import 'package:piggybank/theme/astra-colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../helpers/alert-dialog-builder.dart';
import '../services/database/sqlite-database.dart';
import '../services/platform-file-service.dart';
import 'constants/preferences-keys.dart';
import 'style.dart';
import 'settings-item.dart';

class BackupPage extends StatefulWidget {
  @override
  BackupPageState createState() => BackupPageState();
}

class BackupPageState extends State<BackupPage> {
  // Stored so rebuilds (e.g. toggling a switch) don't refetch preferences
  // and rebuild the page from scratch, which would collapse sections.
  late final Future<void> _preferencesFuture;

  @override
  void initState() {
    super.initState();
    _preferencesFuture = initializePreferences();
  }

  Future<void> initializePreferences() async {
    prefs = await SharedPreferences.getInstance();
    defaultDirectory = await BackupService.getDefaultBackupDirectory();
    fetchAllThePreferences();
    lastBackup = await BackupService.getDateLatestBackup();
    String? c = await BackupService.getStringDateLatestDatabaseCopy();
    if (c != null) {
      lastDatabaseCopyDataStr = c;
    }
  }

  Future<void> createAndShareBackupFile() async {
    try {
      final file = await BackupService.createJsonBackupFile(
        backupFileName: enableVersionAndDateInBackupName
            ? null
            : await BackupService.getDefaultFileName(),
        encryptionPassword: _backupEncryptionPassword(),
      );
      await PlatformFileService.shareOrSaveFile(
        filePath: file.path,
        suggestedName: file.path.split('/').last,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(BackupService.ERROR_MSG)));
      }
    }
  }

  String? _backupEncryptionPassword() {
    final enabled =
        prefs.getBool(PreferencesKeys.enableEncryptedBackup) ?? false;
    if (!enabled) return null;
    final password = prefs.getString(PreferencesKeys.backupPassword);
    if (password == null || password.isEmpty) {
      throw StateError('Backup encryption is enabled without a password');
    }
    return password;
  }

  Future<void> _exportRestorePoint() async {
    try {
      final points = await BackupService.listRestorePoints();
      if (!mounted) return;
      if (points.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No restore points yet.'.i18n)),
        );
        return;
      }

      final formatter = DateFormat.yMMMd().add_Hms();
      final selected = await showDialog<File>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text('Export a restore point'.i18n),
          children: [
            for (final point in points)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, point.file),
                child: Text(formatter.format(point.savedAt.toLocal())),
              ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final file = await BackupService.exportRestorePoint(
        selected,
        encryptionPassword: _backupEncryptionPassword(),
      );
      await PlatformFileService.shareOrSaveFile(filePath: file.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(BackupService.ERROR_MSG)),
        );
      }
    }
  }

  shareDatabase() async {
    // Show a warning dialog explaining this is not the app backup
    AlertDialogBuilder dbDialog = AlertDialogBuilder("Export Database".i18n)
        .addSubtitle(
            "The database export is not the app backup. Use 'Export Backup' to create a backup of your data. The database file is intended for advanced users who want to access the raw data or use it with other apps.".i18n)
        .addTrueButtonName("OK".i18n)
        .addFalseButtonName("Cancel".i18n);
    bool? proceed = await showDialog(
      context: context,
      builder: (BuildContext context) {
        return dbDialog.build(context);
      },
    );

    if (proceed != true) {
      return;
    }

    String databasePath;
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      // For desktop platforms, use application documents directory
      // This ensures we write to a writable location, not inside AppImage mount
      final appDocDir = await getApplicationDocumentsDirectory();
      databasePath = join(appDocDir.path, 'oinkoin');
      // Create directory if it doesn't exist
      final dir = Directory(databasePath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
    } else {
      // For mobile platforms, use the default sqflite path
      databasePath = await getDatabasesPath();
    }

    String _path = join(databasePath, 'movements.db');
    File databaseFile = File.fromUri(Uri.file(_path));

    // Use platform-aware service (share on mobile, save-as on desktop)
    final success = await PlatformFileService.shareOrSaveFile(
      filePath: databaseFile.path,
      suggestedName: 'oinkoin_database.db',
    );

    if (!success) {
      log('Failed to share/save database file');
    }
  }

  storeDatabaseFile(BuildContext context) async {
    try {
      final snapshot = await SqliteDatabase.createDatabaseSnapshot();
      if (snapshot == null) {
        throw StateError('Could not create a database snapshot');
      }
      final stored = await BackupService.storeDatabaseSnapshot(snapshot);
      if (!stored) {
        throw StateError('Could not store the database file');
      }
      final location = await BackupService.getDatabaseCopyLocation();
      String? c = await BackupService.getStringDateLatestDatabaseCopy();
      if (c != null) {
        setState(() {
          lastDatabaseCopyDataStr = c;
        });
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'File stored in %s'.i18n.fill([
          '${location.path}/${BackupService.DATABASE_SNAPSHOT_FILE}'
        ])),
      ));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text("Could not save the database file".i18n),
      ));
    }
  }

  storeBackupFile(BuildContext context) async {
    String? filename = enableVersionAndDateInBackupName
        ? null
        : await BackupService.getDefaultFileName();
    try {
      File backupFile = await BackupService.createJsonBackupFile(
        backupFileName: filename,
        directoryPath: backupFolderPath,
        encryptionPassword: _backupEncryptionPassword(),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('File stored in %s'.i18n.fill([backupFile.path])),
      ));
      await _refreshLastBackup();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(BackupService.ERROR_MSG),
      ));
    }
  }

  late SharedPreferences prefs;
  late String defaultDirectory;

  // Backup related
  late bool enableAutomaticBackup;
  late bool enableVersionAndDateInBackupName;
  late bool enableEncryptedBackup;
  late bool includeDatabaseCopy;
  late BackupRetentionPeriod retention;
  late BackupFrequency frequency;
  late String backupFolderPath;
  bool hasCustomBackupFolder = false;
  late String databaseCopyFolderPath;
  bool hasCustomDatabaseCopyFolder = false;
  DateTime? lastBackup;
  String lastDatabaseCopyDataStr = "-";

  fetchAllThePreferences() {
    enableVersionAndDateInBackupName = PreferencesUtils.getOrDefault<bool>(
        prefs, PreferencesKeys.enableVersionAndDateInBackupName)!;
    enableAutomaticBackup = PreferencesUtils.getOrDefault<bool>(
        prefs, PreferencesKeys.enableAutomaticBackup)!;
    enableEncryptedBackup = PreferencesUtils.getOrDefault<bool>(
        prefs, PreferencesKeys.enableEncryptedBackup)!;
    includeDatabaseCopy = PreferencesUtils.getOrDefault<bool>(
        prefs, PreferencesKeys.backupIncludeDatabase)!;
    final retentionIndex = PreferencesUtils.getOrDefault<int>(
        prefs, PreferencesKeys.backupRetentionIntervalIndex)!;
    retention = BackupRetentionPeriod.values.elementAtOrNull(retentionIndex) ??
        BackupRetentionPeriod.ALWAYS;
    frequency = BackupService.frequencyOf(prefs);
    String customBackupFolderPath = PreferencesUtils.getOrDefault<String>(
        prefs, PreferencesKeys.backupFolderPath)!;
    hasCustomBackupFolder = customBackupFolderPath.isNotEmpty;
    backupFolderPath =
        hasCustomBackupFolder ? customBackupFolderPath : defaultDirectory;
    String customCopyFolderPath = PreferencesUtils.getOrDefault<String>(
        prefs, PreferencesKeys.databaseCopyFolderPath)!;
    hasCustomDatabaseCopyFolder = customCopyFolderPath.isNotEmpty;
    databaseCopyFolderPath = hasCustomDatabaseCopyFolder
        ? customCopyFolderPath
        : backupFolderPath;
  }

  Future<void> _setEncryption(bool enable) async {
    if (enable) {
      final password = await showPasswordInputDialog(context);
      _textController.clear();
      if (password == null) return;
      // The password goes first: encryption is never on without one.
      await prefs.setString(PreferencesKeys.backupPassword,
          BackupService.hashPassword(password));
      await prefs.setBool(PreferencesKeys.enableEncryptedBackup, true);
    } else {
      await prefs.remove(PreferencesKeys.enableEncryptedBackup);
      await prefs.remove(PreferencesKeys.backupPassword);
    }
    if (mounted) setState(fetchAllThePreferences);
  }

  Future<void> _setAutomatic(bool enable) async {
    await prefs.setBool(PreferencesKeys.enableAutomaticBackup, enable);
    if (!mounted) return;
    setState(fetchAllThePreferences);
    // Make the first one now, so the user sees that it works.
    if (enable && await BackupService.shouldCreateAutomaticBackup()) {
      final saved = await BackupService.createAutomaticBackup();
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(BackupService.ERROR_MSG)));
      }
      await _refreshLastBackup();
    }
  }

  Future<void> _refreshLastBackup() async {
    final latest = await BackupService.getDateLatestBackup();
    if (mounted) setState(() => lastBackup = latest);
  }

  Future<void> _pickRetention() async {
    final chosen = await showDialog<BackupRetentionPeriod>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text("How long do you want to keep backups".i18n),
        children: [
          for (final period in BackupRetentionPeriod.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, period),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_retentionLabel(period)),
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    await prefs.setInt(
        PreferencesKeys.backupRetentionIntervalIndex, chosen.index);
    if (mounted) setState(fetchAllThePreferences);
  }

  String _retentionLabel(BackupRetentionPeriod period) => switch (period) {
        BackupRetentionPeriod.ALWAYS => "Never delete".i18n,
        BackupRetentionPeriod.WEEK => "%s days".i18n.fill(["7"]),
        BackupRetentionPeriod.MONTH => "%s days".i18n.fill(["30"]),
      };

  changeBackupFolder() async {
    BackupDirectoryPick pick = await BackupDirectoryService.pickDirectory();
    if (!mounted) return;
    if (pick.outcome == BackupDirectoryPickOutcome.success &&
        pick.path != null) {
      await prefs.setString(PreferencesKeys.backupFolderPath, pick.path!);
      if (pick.uri != null) {
        await prefs.setString(PreferencesKeys.backupFolderUri, pick.uri!);
      } else {
        await prefs.remove(PreferencesKeys.backupFolderUri);
      }
      setState(() {
        fetchAllThePreferences();
      });
      await _refreshLastBackup();
    } else if (pick.outcome == BackupDirectoryPickOutcome.notWritable) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            "The selected folder is not writable. Please choose another one."
                .i18n),
      ));
    }
  }

  resetBackupFolder() {
    prefs.remove(PreferencesKeys.backupFolderPath);
    prefs.remove(PreferencesKeys.backupFolderUri);
    setState(() {
      fetchAllThePreferences();
    });
    _refreshLastBackup();
  }

  changeDatabaseCopyFolder() async {
    BackupDirectoryPick pick = await BackupDirectoryService.pickDirectory();
    if (!mounted) return;
    if (pick.outcome == BackupDirectoryPickOutcome.success &&
        pick.path != null) {
      await prefs.setString(
          PreferencesKeys.databaseCopyFolderPath, pick.path!);
      if (pick.uri != null) {
        await prefs.setString(PreferencesKeys.databaseCopyFolderUri, pick.uri!);
      } else {
        await prefs.remove(PreferencesKeys.databaseCopyFolderUri);
      }
      setState(() {
        fetchAllThePreferences();
      });
    } else if (pick.outcome == BackupDirectoryPickOutcome.notWritable) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            "The selected folder is not writable. Please choose another one."
                .i18n),
      ));
    }
  }

  resetDatabaseCopyFolder() {
    prefs.remove(PreferencesKeys.databaseCopyFolderPath);
    prefs.remove(PreferencesKeys.databaseCopyFolderUri);
    setState(() {
      fetchAllThePreferences();
    });
  }

  final _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  bool _isOkButtonEnabled = false;

  Future<String?> showPasswordInputDialog(BuildContext context) async {
    return await showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return AlertDialog(
              title: Text("Enter an encryption password".i18n),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Once set, you can't see the password".i18n,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  SizedBox(height: 20),
                  TextField(
                    controller: _textController,
                    obscureText: false,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'Enter your password here'.i18n,
                    ),
                    onChanged: (value) {
                      // Update the state of the OK button based on input text
                      setState(() {
                        _isOkButtonEnabled =
                            _textController.text.trim().isNotEmpty;
                      });
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  child: Text('Cancel'.i18n),
                ),
                TextButton(
                  onPressed: _isOkButtonEnabled
                      ? () {
                          Navigator.pop(context, _textController.text.trim());
                        }
                      : null, // Disable if text is empty
                  child: Text('OK'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _hero() {
    final colors = AstraColors.of(context);
    final latest = lastBackup;
    final locale = resolveDateFormatLocaleTag(
        Localizations.localeOf(context).toString());
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: AstraCard(
        color: colors.hero,
        padding: const EdgeInsets.all(20),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onHero),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text("Last backup: ".i18n.replaceAll(RegExp(r'[:：]\s*$'), '')),
              Text(
                latest == null
                    ? '–'
                    : DateFormat.yMMMd(locale).add_Hm().format(latest),
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _switch(String title, String subtitle, bool value,
          Future<void> Function(bool) onChanged) =>
      SwitchListTile(
        title: Text(title, style: titleTextStyle),
        subtitle: Text(subtitle, style: subtitleTextStyle),
        value: value,
        onChanged: onChanged,
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
      );

  List<Widget> _sections() => [
        _hero(),
        SettingsGroup(children: [
          _switch(
            "Enable automatic backup".i18n,
            "Checked when you open the app, nothing runs in the background".i18n,
            enableAutomaticBackup,
            _setAutomatic,
          ),
          if (enableAutomaticBackup)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedPill<BackupFrequency>(
                options: {
                  BackupFrequency.daily: "Every day".i18n,
                  BackupFrequency.weekly: "Every week".i18n,
                  BackupFrequency.monthly: "Every month".i18n,
                },
                selected: frequency,
                onSelected: (value) async {
                  await prefs.setInt(
                      PreferencesKeys.backupFrequencyIndex, value.index);
                  if (mounted) setState(fetchAllThePreferences);
                },
              ),
            ),
        ]),
        SettingsGroup(children: [
          if (BackupDirectoryService.isSupported)
            SettingsItem(
              icon: const Icon(Icons.folder_outlined),
              title: "Destination folder".i18n,
              subtitle: backupFolderPath,
              onPressed: changeBackupFolder,
            ),
          if (BackupDirectoryService.isSupported && hasCustomBackupFolder)
            SettingsItem(
              icon: const Icon(Icons.undo),
              title: "Reset to the default folder".i18n,
              subtitle: defaultDirectory,
              onPressed: resetBackupFolder,
            ),
          SettingsItem(
            icon: const Icon(Icons.auto_delete_outlined),
            title: "Automatic backup retention".i18n,
            subtitle: _retentionLabel(retention),
            onPressed: _pickRetention,
          ),
          _switch(
            "Backup encryption".i18n,
            "Enable if you want to have encrypted backups".i18n,
            enableEncryptedBackup,
            _setEncryption,
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: FilledButton(
              onPressed: _storing
                  ? null
                  : () async {
                      setState(() => _storing = true);
                      await storeBackupFile(context);
                      if (mounted) setState(() => _storing = false);
                    },
              child: Text('Back up now'.i18n),
            ),
          ),
        ),
        SettingsGroup(children: [
          SettingsItem(
            icon: const Icon(Icons.settings_backup_restore),
            title: 'Restore Backup'.i18n,
            subtitle: "Restore data from a backup file".i18n,
            onPressed: () => BackupRestoreDialog.importFromBackupFile(context),
          ),
          SettingsItem(
            icon: const Icon(Icons.ios_share),
            title: 'Export Backup'.i18n,
            subtitle: "Share the backup file".i18n,
            onPressed: createAndShareBackupFile,
          ),
          SettingsItem(
            icon: const Icon(Icons.history),
            title: 'Export a restore point'.i18n,
            subtitle: 'A copy of your data from before a restore'.i18n,
            onPressed: _exportRestorePoint,
          ),
        ]),
        SettingsGroup(children: [
          ExpansionTile(
            maintainState: true,
            shape: const Border(),
            title: Text("Database".i18n, style: titleTextStyle),
            subtitle: Text(
              "Raw database file for advanced use. Not a backup, and it cannot be encrypted."
                  .i18n,
              style: subtitleTextStyle,
            ),
            children: _databaseItems(),
          ),
        ]),
      ];

  List<Widget> _databaseItems() => [
        _switch(
          "Include version and date in the name".i18n,
          "File will have a unique name".i18n,
          enableVersionAndDateInBackupName,
          (value) async {
            await prefs.setBool(
                PreferencesKeys.enableVersionAndDateInBackupName, value);
            if (mounted) setState(fetchAllThePreferences);
          },
        ),
        SettingsItem(
          icon: const Icon(Icons.dataset_outlined),
          title: 'Export Database'.i18n,
          subtitle: "Share the database file".i18n,
          onPressed: shareDatabase,
        ),
        SettingsItem(
          icon: const Icon(Icons.storage),
          title: 'Store the database on disk'.i18n,
          subtitle: "Last database copy: ".i18n + lastDatabaseCopyDataStr,
          onPressed: () => storeDatabaseFile(context),
        ),
        if (BackupDirectoryService.isSupported)
          SettingsItem(
            icon: const Icon(Icons.folder_outlined),
            title: "Destination folder".i18n,
            subtitle: databaseCopyFolderPath,
            onPressed: changeDatabaseCopyFolder,
          ),
        if (BackupDirectoryService.isSupported && hasCustomDatabaseCopyFolder)
          SettingsItem(
            icon: const Icon(Icons.undo),
            title: "Follow the backup destination".i18n,
            subtitle: backupFolderPath,
            onPressed: resetDatabaseCopyFolder,
          ),
        _switch(
          "Save database automatically".i18n,
          "Automatically keep a fresh copy in the storage folder".i18n,
          includeDatabaseCopy,
          (value) async {
            await prefs.setBool(PreferencesKeys.backupIncludeDatabase, value);
            if (mounted) setState(fetchAllThePreferences);
          },
        ),
      ];

  bool _storing = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text("Backup".i18n)),
        body: FutureBuilder(
          future: _preferencesFuture,
          builder: (context, snapshot) =>
              snapshot.connectionState == ConnectionState.done
                  ? ListView(
                      padding: const EdgeInsets.only(bottom: 16),
                      children: _sections(),
                    )
                  : const Center(child: CircularProgressIndicator()),
        ),
      );
}
