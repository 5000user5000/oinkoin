import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:typed_data';

import 'package:i18n_extension/default.i18n.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' show basename, join;
import 'package:path_provider/path_provider.dart';
import 'package:piggybank/models/backup.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/models/budget.dart';
import 'package:piggybank/models/wallet.dart';
import 'package:piggybank/models/currency.dart';
import 'package:piggybank/services/database/exceptions.dart';
import 'package:piggybank/services/backup-directory-service.dart';
import 'package:piggybank/services/preferences-backup-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:piggybank/settings/backup-retention-period.dart';
import 'package:piggybank/settings/currencies-page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../settings/constants/preferences-keys.dart';
import '../settings/preferences-utils.dart';
import 'database/database-interface.dart';

import 'package:crypto/crypto.dart';

import 'database/sqlite-database.dart';
import 'local-backup-format.dart';
import 'logger.dart';
import 'restore-review.dart';

enum BackupRestoreResult {
  restored,
  restoredWithPreferenceErrors,
  unresolvedTransfer,
  restorePointFailed,
  reviewChanged,
  failed,
}

class _UnresolvedBackupTransfer implements Exception {
  const _UnresolvedBackupTransfer();
}

class _RestorePointFailure implements Exception {
  const _RestorePointFailure();
}

class _RestoreReviewChanged implements Exception {
  const _RestoreReviewChanged();
}

/// BackupService contains the methods to create/restore backup file
class BackupService {
  static final _logger = Logger.withClass(BackupService);

  static const String DEFAULT_STORAGE_DIR =
      "/storage/emulated/0/Documents/oinkoin";

  static const String MANDATORY_BACKUP_SUFFIX = "obackup.json";
  static const _restorePointPrefix = 'restore_point_';

  static String ERROR_MSG =
      "Unable to create a backup: please, delete manually the old backup".i18n;

  static const Duration AUTOMATIC_BACKUP_THRESHOLD = Duration(hours: 1);

  /// Shortest time between two automatic attempts, whatever their outcome. An
  /// unavailable folder or a wrong clock must not cost a full export on every
  /// app switch.
  static const Duration AUTOMATIC_BACKUP_RETRY = Duration(hours: 1);

  @visibleForTesting
  static DateTime? lastAutomaticAttempt;

  /// Names of the backups written by this app:
  /// `<app>_<version>_<date>_<uuid>_obackup.json` or `<app>_<uuid>_obackup.json`.
  static final _ownBackupName = RegExp(
    r'^\w+?(_[\w.+-]+)?_[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}_obackup\.json$',
  );

  /// Whether cleanup may consider [fileName]. The folder can be shared with
  /// other apps, devices or files the user renamed to keep; those never match.
  @visibleForTesting
  static bool isOwnBackup(String fileName) => _ownBackupName.hasMatch(fileName);

  /// Whether a new backup is due. Days are calendar days: a backup made last
  /// evening does not keep today's from being made this morning.
  @visibleForTesting
  static bool isBackupDue(
    DateTime? latest,
    DateTime now,
    BackupFrequency frequency,
  ) {
    if (latest == null) return true;
    // A date in the future means the clock was moved; start over.
    if (latest.isAfter(now)) return true;
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(latest.year, latest.month, latest.day))
        .inDays;
    return switch (frequency) {
      BackupFrequency.daily => days >= 1,
      BackupFrequency.weekly => days >= 7,
      BackupFrequency.monthly =>
        now.year != latest.year || now.month != latest.month,
    };
  }

  static BackupFrequency frequencyOf(SharedPreferences prefs) {
    final index = PreferencesUtils.getOrDefault<int>(
      prefs,
      PreferencesKeys.backupFrequencyIndex,
    )!;
    return BackupFrequency.values.elementAtOrNull(index) ??
        BackupFrequency.daily;
  }

  // not final because it is swapped in the tests
  static DatabaseInterface database = ServiceConfig.database;

  /// Test-only Android override. `Platform.isAndroid` is false on desktop
  /// test hosts, so SAF-gated behavior is exercised by setting this to true
  /// and resetting it afterwards. Null (the default) uses the real platform.
  @visibleForTesting
  static bool? debugOverrideIsAndroid;

  static bool get _isAndroid => debugOverrideIsAndroid ?? Platform.isAndroid;

  /// Gets the platform-appropriate default backup directory
  /// Android: /storage/emulated/0/Documents/oinkoin
  /// Linux/Desktop: ~/Documents/oinkoin
  static Future<String> getDefaultBackupDirectory() async {
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      // Desktop: use Documents directory
      final documentsDir = await getApplicationDocumentsDirectory();
      return '${documentsDir.parent.path}/Documents/oinkoin';
    } else {
      // Android/iOS: use the original path
      return DEFAULT_STORAGE_DIR;
    }
  }

  /// Gets the directory backups are currently stored in: the custom folder
  /// chosen by the user in the backup settings, or the platform default when
  /// none has been set.
  static Future<String> getBackupDirectory() async {
    var prefs = await SharedPreferences.getInstance();
    String customBackupFolderPath = PreferencesUtils.getOrDefault<String>(
      prefs,
      PreferencesKeys.backupFolderPath,
    )!;
    if (customBackupFolderPath.isNotEmpty) {
      return customBackupFolderPath;
    }
    return await getDefaultBackupDirectory();
  }

  /// Returns the SAF URI of the user-picked Android backup folder when
  /// [directoryPath] refers to it. Scoped storage blocks direct file writes
  /// into such a folder, so every operation targeting it must go through the
  /// Storage Access Framework instead. Returns null for every other
  /// destination.
  static Future<String?> _getSafFolderUri(String? directoryPath) async {
    if (!_isAndroid || directoryPath == null) {
      return null;
    }
    var prefs = await SharedPreferences.getInstance();
    String customBackupFolderPath = PreferencesUtils.getOrDefault<String>(
      prefs,
      PreferencesKeys.backupFolderPath,
    )!;
    String backupFolderUri = PreferencesUtils.getOrDefault<String>(
      prefs,
      PreferencesKeys.backupFolderUri,
    )!;
    if (customBackupFolderPath.isEmpty ||
        backupFolderUri.isEmpty ||
        directoryPath != customBackupFolderPath) {
      return null;
    }
    return backupFolderUri;
  }

  /// Returns the SAF URI of the active custom Android backup folder, or null
  /// when backups are stored in a plain filesystem directory.
  static Future<String?> _getActiveSafFolderUri() async {
    if (!_isAndroid) {
      return null;
    }
    var prefs = await SharedPreferences.getInstance();
    String customBackupFolderPath = PreferencesUtils.getOrDefault<String>(
      prefs,
      PreferencesKeys.backupFolderPath,
    )!;
    return await _getSafFolderUri(customBackupFolderPath);
  }

  /// Generates a backup file name containing the app package name, version, and current time.
  static Future<String> generateBackupFileName() async {
    // Get app information
    final packageInfo = await PackageInfo.fromPlatform();
    final appName = packageInfo.packageName.split(".").last; // The package name
    final version = packageInfo.version; // The app version

    // Get current date and time
    final now = DateTime.now();
    final dateStr = now.toIso8601String().split(".")[0]; // Strip milliseconds
    final formattedDate = dateStr.replaceAll(
      ":",
      "-",
    ); // Replace colon to avoid issues in file naming

    // Construct the file name
    return "${appName}_${version}_${formattedDate}_${Uuid().v4()}_${MANDATORY_BACKUP_SUFFIX}";
  }

  /// Creates a unique name without including the application version or date.
  static Future<String> getDefaultFileName() async {
    final packageInfo = await PackageInfo.fromPlatform();
    final appName = packageInfo.packageName.split(".").last; // The package name
    return "${appName}_${Uuid().v4()}_${MANDATORY_BACKUP_SUFFIX}";
  }

  /// Creates a JSON backup file.
  /// [backupFileName] - optional, if not specified uses the generated backup file name.
  /// [directoryPath] - optional, if not specified it uses the application's documents directory.
  /// [encryptionPassword] - optional, if provided, encrypts the backup JSON string with the password.
  static Future<File> createJsonBackupFile({
    String? backupFileName,
    String? directoryPath,
    String? encryptionPassword,
  }) async {
    final result = await _createLocalBackup(
      backupFileName: backupFileName,
      directoryPath: directoryPath,
      encryptionPassword: encryptionPassword,
    );
    return result.file;
  }

  static Future<({File file, int recordCount})> _createLocalBackup({
    String? backupFileName,
    String? directoryPath,
    String? encryptionPassword,
    Backup? snapshot,
    bool useSaf = true,
  }) async {
    try {
      _logger.info('Starting backup creation...');

      // Generate backup file name if not provided
      backupFileName ??= await generateBackupFileName();
      if (backupFileName != basename(backupFileName)) {
        throw ArgumentError('Backup filename must be a basename');
      }

      // Use the provided directory path or default to the application's documents directory
      final path = directoryPath != null
          ? Directory(directoryPath)
          : await getApplicationDocumentsDirectory();

      // Android custom folders are only writable through the Storage Access
      // Framework: scoped storage blocks direct file writes outside the
      // app-specific directories even when a persistable URI grant exists.
      final safFolderUri = useSaf ? await _getSafFolderUri(directoryPath) : null;

      // Ensure the directory exists (raw file writes only)
      if (safFolderUri == null) {
        await path.create(recursive: true);
      }

      final backup = snapshot ?? await _collectLocalBackup();
      var backupJson = LocalBackupFormat.encode(backup);
      if (encryptionPassword != null && encryptionPassword.isNotEmpty) {
        backupJson = encryptData(backupJson, encryptionPassword);
      }

      // The staging directory is unique even for an explicitly named backup.
      // A filesystem destination stages on the same volume for atomic rename.
      final parent = safFolderUri == null
          ? path
          : await getTemporaryDirectory();
      final staging = await parent.createTemp('.astra_backup_');
      try {
        final stagedFile = File(join(staging.path, 'backup.tmp'));
        await stagedFile.writeAsString(backupJson, flush: true);
        final verified = await prepareLocalBackup(
          stagedFile,
          encryptionPassword: encryptionPassword,
        );
        if (!verified.hasChecksum) {
          throw const FormatException('Generated backup has no checksum');
        }
        final destination = File(join(path.path, backupFileName));
        if (safFolderUri == null) {
          await stagedFile.rename(destination.path);
        } else {
          final written = await BackupDirectoryService.writeBackupFile(
            safFolderUri,
            backupFileName,
            stagedFile.path,
            verifyNewDocument: true,
          );
          if (!written) throw StateError('Could not publish verified backup');
        }
        _logger.info('Backup created and verified');
        return (file: destination, recordCount: verified.data.records.length);
      } finally {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          _logger.warning('Could not clear the backup staging directory');
        }
      }
    } catch (e) {
      _logger.error('Failed to create backup (${e.runtimeType})');
      rethrow;
    }
  }

  static Future<Backup> _collectLocalBackup({DatabaseInterface? source}) async {
    final db = source ?? database;
    final info = await PackageInfo.fromPlatform();
    final prefs = await SharedPreferences.getInstance();
    final userCurrencies = prefs.getString(PreferencesKeys.userCurrencies);
    final preferences = PreferencesBackupService.exportPreferences(prefs);

    if (db is SqliteDatabase) {
      return db.readLocalBackup(
        packageName: info.packageName,
        appVersion: info.version,
        userCurrencies: userCurrencies,
        preferences: preferences,
      );
    }

    // Support older database implementations that do not expose budgets.
    List<Budget> budgets = [];
    try {
      budgets = await db.getBudgets();
    } catch (_) {
      _logger.warning('Budget collection is unavailable for backup');
    }
    return Backup(
      info.packageName,
      info.version,
      SqliteDatabase.version.toString(),
      await db.getAllCategories(),
      await db.getAllRecords(),
      await db.getRecurrentRecordPatterns(),
      await db.getAllRecordTagAssociations(),
      wallets: await db.getAllWallets(),
      profiles: await db.getAllProfiles(),
      budgets: budgets,
      userCurrencies: userCurrencies,
      preferences: preferences,
    );
  }

  static Future<Directory> getRestorePointDirectory() async {
    final root = Platform.isAndroid
        ? await BackupDirectoryService.getAndroidNoBackupDirectory()
        : (await getApplicationSupportDirectory()).path;
    return Directory(join(root, 'restore_points'));
  }

  static Future<Directory> _restoreExportDirectory() async =>
      Directory(join((await getTemporaryDirectory()).path, 'restore_exports'));

  /// Removes only app-owned restore points and temporary share copies.
  static Future<void> clearRestorePoints({
    Directory? pointDirectory,
    Directory? exportDirectory,
  }) async {
    for (final directory in [
      pointDirectory ?? await getRestorePointDirectory(),
      exportDirectory ?? await _restoreExportDirectory(),
    ]) {
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }

  static Future<List<({File file, DateTime savedAt})>> listRestorePoints({
    Directory? directory,
  }) async {
    final folder = directory ?? await getRestorePointDirectory();
    if (!await folder.exists()) return [];

    final points = <({File file, DateTime savedAt})>[];
    await for (final entry in folder.list(followLinks: false)) {
      final name = basename(entry.path);
      if (entry is File &&
          name.startsWith(_restorePointPrefix) &&
          name.endsWith(MANDATORY_BACKUP_SUFFIX)) {
        points.add((file: entry, savedAt: await entry.lastModified()));
      }
    }
    points.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return points;
  }

  /// A restore point stays private. Only an explicitly requested export is
  /// copied out for the share flow, using the current backup password setting.
  static Future<File> exportRestorePoint(
    File point, {
    String? encryptionPassword,
    Directory? exportDirectory,
  }) async {
    final prepared = await prepareLocalBackup(point);
    if (!prepared.hasChecksum) {
      throw const FormatException('Restore point has no checksum');
    }
    final data = prepared.data;
    data.created_at = prepared.createdAt?.millisecondsSinceEpoch ?? data.created_at;
    final destination = exportDirectory ?? await _restoreExportDirectory();
    final result = await _createLocalBackup(
      backupFileName: '$_restorePointPrefix${await generateBackupFileName()}',
      directoryPath: destination.path,
      encryptionPassword: encryptionPassword,
      snapshot: data,
      useSaf: false,
    );
    return result.file;
  }

  /// Determines if an automatic backup should be created.
  /// Asked when the app opens or comes back, never in the background.
  static Future<bool> shouldCreateAutomaticBackup() async {
    try {
      var prefs = await SharedPreferences.getInstance();

      // Use PreferencesUtils for enableAutomaticBackup
      bool enableAutomaticBackup = PreferencesUtils.getOrDefault<bool>(
        prefs,
        PreferencesKeys.enableAutomaticBackup,
      )!;

      if (!enableAutomaticBackup) {
        _logger.debug("Automatic backup disabled in settings");
        return false;
      }

      final now = DateTime.now();
      final attempt = lastAutomaticAttempt;
      if (attempt != null &&
          now.difference(attempt).abs() < AUTOMATIC_BACKUP_RETRY) {
        return false;
      }
      final shouldBackup = isBackupDue(
        await getDateLatestBackup(),
        now,
        frequencyOf(prefs),
      );
      _logger.debug('Automatic backup due: $shouldBackup');
      return shouldBackup;
    } catch (e, st) {
      _logger.handle(e, st, 'Error checking if automatic backup is needed');
      return false;
    }
  }

  /// File name of the database snapshot stored next to automatic backups.
  /// Fixed name on purpose: it is overwritten in place and never touched
  /// by retention cleanup, which only removes `*_obackup.json` files.
  static const String DATABASE_SNAPSHOT_FILE = 'oinkoin_database.db';

  /// Quiet time after a write before the copy starts, so that entering
  /// several records costs one copy instead of one each.
  static const Duration _copyDelay = Duration(seconds: 5);
  static Timer? _copyTimer;
  static bool _copyRunning = false;
  static bool _copyDirty = false;

  /// Schedules a database copy after a database write (see
  /// `SqliteDatabase.onDatabaseChanged`). Copies run one at a time; a
  /// write landing mid-copy marks it dirty so one more copy follows.
  /// Failures only log and never propagate to the write path.
  static void scheduleDatabaseCopy() {
    _copyTimer?.cancel();
    _copyTimer = Timer(_copyDelay, _runDatabaseCopy);
  }

  static Future<void> _runDatabaseCopy() async {
    if (_copyRunning) {
      _copyDirty = true;
      return;
    }
    do {
      _copyDirty = false;
      _copyRunning = true;
      try {
        var prefs = await SharedPreferences.getInstance();
        bool includeDatabaseCopy = PreferencesUtils.getOrDefault<bool>(
          prefs,
          PreferencesKeys.backupIncludeDatabase,
        )!;
        if (!includeDatabaseCopy) return;
        final snapshot = await SqliteDatabase.createDatabaseSnapshot();
        if (snapshot != null) {
          await storeDatabaseSnapshot(snapshot);
        }
      } catch (e, st) {
        _logger.handle(e, st, 'Failed to store scheduled database copy');
      } finally {
        _copyRunning = false;
      }
    } while (_copyDirty);
  }

  /// Where database copies go: the dedicated copy folder when set,
  /// otherwise the backup destination. Returns the display path and, on
  /// Android custom folders, the SAF URI to write through.
  static Future<({String path, String? uri})>
      getDatabaseCopyLocation() async {
    var prefs = await SharedPreferences.getInstance();
    String copyFolderPath = PreferencesUtils.getOrDefault<String>(
      prefs,
      PreferencesKeys.databaseCopyFolderPath,
    )!;
    if (copyFolderPath.isNotEmpty) {
      String copyFolderUri = PreferencesUtils.getOrDefault<String>(
        prefs,
        PreferencesKeys.databaseCopyFolderUri,
      )!;
      return (
        path: copyFolderPath,
        uri: copyFolderUri.isEmpty ? null : copyFolderUri
      );
    }
    final backupDir = await getBackupDirectory();
    return (path: backupDir, uri: await _getSafFolderUri(backupDir));
  }

  /// Stores an already-created database [snapshot] into the database copy
  /// location (dedicated folder or backup destination), through SAF on
  /// Android custom folders and by plain copy elsewhere.
  static Future<bool> storeDatabaseSnapshot(File snapshot) async {
    final location = await getDatabaseCopyLocation();
    return storeDatabaseCopy(snapshot, location.path, location.uri);
  }

  /// Stores an already-created database [snapshot] into [backupDir],
  /// through SAF on Android custom folders and by plain copy elsewhere.
  /// Always deletes the snapshot afterwards. Returns false on failure.
  static Future<bool> storeDatabaseCopy(
    File snapshot,
    String backupDir, [
    String? safFolderUri,
  ]) async {
    try {
      if (safFolderUri != null) {
        final written = await BackupDirectoryService.writeBackupFile(
            safFolderUri, DATABASE_SNAPSHOT_FILE, snapshot.path);
        if (!written) {
          throw StateError(
              'Could not write $DATABASE_SNAPSHOT_FILE into the backup folder');
        }
      } else {
        await snapshot.copy(join(backupDir, DATABASE_SNAPSHOT_FILE));
      }
      _logger.info('Database copy stored');
      return true;
    } catch (e, st) {
      _logger.handle(e, st, 'Failed to store database copy');
      return false;
    } finally {
      if (await snapshot.exists()) {
        await snapshot.delete();
      }
    }
  }

  static Future<bool>? _pendingAutomaticBackup;

  static Future<bool> createAutomaticBackup() {
    lastAutomaticAttempt = DateTime.now();
    return _pendingAutomaticBackup ??= _createAutomaticBackup().whenComplete(
      () => _pendingAutomaticBackup = null,
    );
  }

  static Future<bool> _createAutomaticBackup() async {
    var prefs = await SharedPreferences.getInstance();

    // Retrieve preferences using PreferencesUtils
    bool enableAutomaticBackup = PreferencesUtils.getOrDefault<bool>(
      prefs,
      PreferencesKeys.enableAutomaticBackup,
    )!;
    bool includeDatabaseCopy = PreferencesUtils.getOrDefault<bool>(
      prefs,
      PreferencesKeys.backupIncludeDatabase,
    )!;
    if (!enableAutomaticBackup && !includeDatabaseCopy) {
      log("No automatic backup set");
      return false;
    }

    bool enableEncryptedBackup = PreferencesUtils.getOrDefault<bool>(
      prefs,
      PreferencesKeys.enableEncryptedBackup,
    )!;
    String? backupPassword = PreferencesUtils.getOrDefault<String?>(
      prefs,
      PreferencesKeys.backupPassword,
    );
    bool enableVersionAndDateInBackupName = PreferencesUtils.getOrDefault<bool>(
      prefs,
      PreferencesKeys.enableVersionAndDateInBackupName,
    )!;

    String? filename = !enableVersionAndDateInBackupName
        ? await getDefaultFileName()
        : null;

    try {
      var saved = false;
      if (enableAutomaticBackup) {
        if (enableEncryptedBackup && (backupPassword?.isEmpty ?? true)) {
          throw StateError('Backup encryption is enabled without a password');
        }
        final result = await _createLocalBackup(
          backupFileName: filename,
          directoryPath: await getBackupDirectory(),
          encryptionPassword: enableEncryptedBackup ? backupPassword : null,
        );
        saved = true;
        if (result.recordCount > 0) {
          try {
            await removeOldAutomaticBackups(
              protectedFileName: basename(result.file.path),
            );
          } catch (_) {
            _logger.warning('Backup saved but retention cleanup failed');
          }
        }
      }
      if (includeDatabaseCopy) {
        final snapshot = await SqliteDatabase.createDatabaseSnapshot();
        if (snapshot != null) {
          final copied = await storeDatabaseSnapshot(snapshot);
          saved = saved || copied;
        }
      }
      return saved;
    } catch (e) {
      _logger.error('Automatic backup failed (${e.runtimeType})');
      return false;
    }
  }

  static Future<DateTime?> getDateLatestDatabaseCopy() async {
    try {
      final location = await getDatabaseCopyLocation();
      if (location.uri != null) {
        final files =
            await BackupDirectoryService.listBackupFiles(location.uri!);
        for (final file in files) {
          if (file.name == DATABASE_SNAPSHOT_FILE &&
              file.lastModifiedMs != null &&
              file.lastModifiedMs! > 0) {
            return DateTime.fromMillisecondsSinceEpoch(file.lastModifiedMs!);
          }
        }
        return null;
      }
      final copy = File(join(location.path, DATABASE_SNAPSHOT_FILE));
      if (!await copy.exists()) return null;
      return (await copy.stat()).modified;
    } catch (e, st) {
      _logger.handle(e, st, 'Failed to read database copy date');
      return null;
    }
  }

  /// Whether an automatic database copy should be stored: enabled and the
  /// existing copy missing or older than the backup threshold.
  static Future<bool> shouldCreateAutomaticDatabaseCopy() async {
    try {
      var prefs = await SharedPreferences.getInstance();
      bool includeDatabaseCopy = PreferencesUtils.getOrDefault<bool>(
        prefs,
        PreferencesKeys.backupIncludeDatabase,
      )!;
      if (!includeDatabaseCopy) return false;

      final latestCopyDate = await getDateLatestDatabaseCopy();
      if (latestCopyDate == null) {
        _logger.info("No database copy found, automatic copy needed");
        return true;
      }
      return DateTime.now().difference(latestCopyDate) >
          AUTOMATIC_BACKUP_THRESHOLD;
    } catch (e, st) {
      _logger.handle(e, st, 'Error checking if automatic copy is needed');
      return false;
    }
  }

  /// Removes old automatic backups based on the retention policy.
  static Future<bool> removeOldAutomaticBackups({
    String? protectedFileName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final index = PreferencesUtils.getOrDefault<int?>(
      prefs,
      PreferencesKeys.backupRetentionIntervalIndex,
    );
    if (index == null ||
        index < 0 ||
        index >= BackupRetentionPeriod.values.length) {
      return false;
    }
    final period = BackupRetentionPeriod.values[index];
    if (period == BackupRetentionPeriod.ALWAYS) return false;
    final safFolderUri = await _getActiveSafFolderUri();
    if (safFolderUri != null) {
      return _removeOldSafBackups(
        safFolderUri,
        period,
        protectedFileName: protectedFileName,
      );
    }
    return removeOldBackups(
      period,
      Directory(await getBackupDirectory()),
      protectedFileName: protectedFileName,
    );
  }

  /// Imports data from a backup file. If an encryption password is provided,
  /// it attempts to decrypt the file content before importing.
  ///
  /// [inputFile] - the backup file to import.
  /// [encryptionPassword] - optional, if provided, attempts to decrypt the backup file content.
  static Future<PreparedLocalBackup> prepareLocalBackup(
    File file, {
    String? encryptionPassword,
  }) async {
    var content = await file.readAsString();
    if (encryptionPassword != null && encryptionPassword.isNotEmpty) {
      content = decryptData(content, encryptionPassword);
    }
    final prepared = LocalBackupFormat.decode(content);
    final schema = int.tryParse(prepared.data.databaseVersion ?? '');
    if (schema != null && schema > SqliteDatabase.version) {
      throw const FormatException(
        'Backup database version is newer than the app',
      );
    }
    return prepared;
  }

  static Future<bool> importDataFromBackupFile(
    File inputFile, {
    String? encryptionPassword,
  }) async {
    try {
      final prepared = await prepareLocalBackup(
        inputFile,
        encryptionPassword: encryptionPassword,
      );
      return await restorePreparedBackup(prepared);
    } catch (error) {
      _logger.error('Could not prepare backup (${error.runtimeType})');
      return false;
    }
  }

  static bool _restoreInProgress = false;

  static Future<RestoreReview> reviewPreparedBackup(
    PreparedLocalBackup prepared,
  ) async {
    final local = await _collectLocalBackup();
    return RestoreReview.compare(prepared.newRestoreData(), local);
  }

  static Future<bool> restorePreparedBackup(
    PreparedLocalBackup prepared,
  ) async {
    final result = await restorePreparedBackupWithResult(prepared);
    return result == BackupRestoreResult.restored ||
        result == BackupRestoreResult.restoredWithPreferenceErrors;
  }

  static Future<BackupRestoreResult> restorePreparedBackupWithResult(
    PreparedLocalBackup prepared, {
    Future<Directory> Function()? restorePointDirectory,
    RestoreReview? confirmedReview,
  }) async {
    if (_restoreInProgress) return BackupRestoreResult.failed;
    _restoreInProgress = true;
    File? restorePoint;
    var committed = false;
    try {
      final db = database;
      if ((restorePointDirectory != null || confirmedReview != null) &&
          db is! SqliteDatabase) {
        throw const _RestorePointFailure();
      }
      final backup = prepared.newRestoreData();
      final portablePreferences = <String, dynamic>{
        ...backup.preferences,
        if (!backup.preferences.containsKey(PreferencesKeys.userCurrencies) &&
            backup.userCurrencies != null)
          PreferencesKeys.userCurrencies: backup.userCurrencies,
      };
      SharedPreferences? prefs;
      if (portablePreferences.isNotEmpty) {
        try {
          prefs = await SharedPreferences.getInstance();
        } catch (_) {
          _logger.warning('Portable settings are unavailable for restore');
        }
      }
      final incomingWalletsEnabled =
          portablePreferences[PreferencesKeys.walletsEnabled];
      final walletsEnabled = prefs != null && incomingWalletsEnabled is bool
          ? incomingWalletsEnabled
          : ServiceConfig.walletsEnabled;

      var preferencesApplied = portablePreferences.isEmpty;
      Future<void> applyPreferences() async {
        final target = prefs;
        if (target == null || portablePreferences.isEmpty) return;
        try {
          preferencesApplied = await PreferencesBackupService.restorePreferences(
            target,
            portablePreferences,
          );
          if (!preferencesApplied) await target.reload();
          ServiceConfig.initBudgetsEnabled();
          ServiceConfig.initWalletsEnabled();
          _loadRestoredCustomCurrencies(
            target.getString(PreferencesKeys.userCurrencies),
          );
        } catch (_) {
          preferencesApplied = false;
          _logger.warning('Could not finish restoring portable settings');
        }
      }
      Future<void> merge(DatabaseInterface scoped) async {
        final local = restorePointDirectory != null || confirmedReview != null
            ? await _collectLocalBackup(source: scoped)
            : null;
        if (confirmedReview != null &&
            RestoreReview.compare(backup, local!).revision !=
                confirmedReview.revision) {
          throw const _RestoreReviewChanged();
        }
        if (restorePointDirectory != null) {
          try {
            final directory = await restorePointDirectory();
            final result = await _createLocalBackup(
              backupFileName:
                  '$_restorePointPrefix${await generateBackupFileName()}',
              directoryPath: directory.path,
              snapshot: local,
              useSaf: false,
            );
            restorePoint = result.file;
          } catch (_) {
            throw const _RestorePointFailure();
          }
        }
        await _mergeBackup(scoped, backup, walletsEnabled: walletsEnabled);
      }

      if (db is SqliteDatabase) {
        await db.restoreAtomically(merge, applyPreferences: applyPreferences);
      } else {
        await merge(db);
        await applyPreferences();
      }

      committed = true;
      _logger.info('Backup data restored');
      return preferencesApplied
          ? BackupRestoreResult.restored
          : BackupRestoreResult.restoredWithPreferenceErrors;
    } on _UnresolvedBackupTransfer {
      _logger.warning(
        'Backup restore stopped because a transfer could not be mapped',
      );
      return BackupRestoreResult.unresolvedTransfer;
    } on _RestorePointFailure {
      _logger.warning(
        'Restore stopped because a private restore point could not be saved',
      );
      return BackupRestoreResult.restorePointFailed;
    } on _RestoreReviewChanged {
      return BackupRestoreResult.reviewChanged;
    } catch (error) {
      _logger.error('Could not restore backup (${error.runtimeType})');
      return BackupRestoreResult.failed;
    } finally {
      if (!committed && restorePoint != null) {
        try {
          await restorePoint!.delete();
        } on FileSystemException {
          _logger.warning('Could not remove an unused restore point');
        }
      }
      _restoreInProgress = false;
    }
  }

  static Future<void> _mergeBackup(
    DatabaseInterface database,
    Backup backup, {
    required bool walletsEnabled,
  }) async {
    // Insert profiles and build backup_id → new_db_id mapping
    final profileIdMap =
        <int, int>{}; // backup profile id → new db profile id
    int? fallbackProfileId;
    var profilesCreated = 0;
    var profilesReused = 0;

    if (backup.profiles.isNotEmpty) {
      // Check if a default profile already exists in the database
      final existingDefaultProfile = await database.getDefaultProfile();
      final int? existingDefaultProfileId = existingDefaultProfile?.id;

      for (var backupProfile in backup.profiles) {
        final backupId = backupProfile.id;

        if (backupProfile.isDefault && existingDefaultProfileId != null) {
          // Reuse the existing Default Profile instead of creating a duplicate
          profilesReused++;
          if (backupId != null) {
            profileIdMap[backupId] = existingDefaultProfileId;
          }
          fallbackProfileId = existingDefaultProfileId;
        } else {
          backupProfile.id = null;
          final newId = await database.addProfile(backupProfile);
          profilesCreated++;
          if (backupId != null) {
            profileIdMap[backupId] = newId;
          }
          if (backupProfile.isDefault) fallbackProfileId = newId;
        }
      }
    } else {
      // Old backup with no profiles: assign everything to the existing Default Profile
      final defaultProfile = await database.getDefaultProfile();
      fallbackProfileId = defaultProfile?.id;
    }

    // Insert wallets and build backup_id → new_db_id mapping
    final walletIdMap = <int, int>{}; // backup wallet id → new db wallet id
    var walletsCreated = 0;
    var walletsReused = 0;
    var walletsOverwritten = 0;

    // A default wallet that no record, recurrent pattern or budget on this
    // device references is still the pristine placeholder created
    // automatically (fresh install, data reset, or addProfile() during this
    // import), not genuine user data. When the backup carries a default
    // wallet for the same profile, the placeholder must be overwritten with
    // the backup's real values (name, color, icon, currency, initial
    // amount, flags) instead of being reused untouched - otherwise the
    // restored balance drops the backup wallet's initial amount. Computed
    // lazily, before records, patterns and budgets are restored, so only
    // pre-existing device data is considered.
    final placeholderByWalletId = <int, bool>{};
    Future<bool> isPlaceholderWallet(Wallet wallet) async {
      final walletId = wallet.id;
      if (walletId != null && placeholderByWalletId.containsKey(walletId)) {
        return placeholderByWalletId[walletId]!;
      }
      bool referencesWallet(int? referenceId) =>
          referenceId != null && referenceId == wallet.id;
      final records =
          await database.getAllRecords(profileId: wallet.profileId);
      final patterns = await database
          .getRecurrentRecordPatterns(profileId: wallet.profileId);
      final budgets = await database.getBudgets(profileId: wallet.profileId);
      final isReferenced = records.any((record) =>
              record != null &&
              (referencesWallet(record.walletId) ||
                  referencesWallet(record.transferWalletId))) ||
          patterns.any((pattern) =>
              referencesWallet(pattern.walletId) ||
              referencesWallet(pattern.transferWalletId)) ||
          budgets.any((budget) => budget.walletIds.contains(wallet.id));
      final isPlaceholder = !isReferenced;
      if (walletId != null) {
        placeholderByWalletId[walletId] = isPlaceholder;
      }
      return isPlaceholder;
    }

    // Get all existing wallets grouped by profile for name-based merging
    final existingWalletsByProfile = <int?, List<Wallet>>{};
    for (var profileId in profileIdMap.values.toSet()) {
      final wallets = await database.getAllWallets(profileId: profileId);
      existingWalletsByProfile[profileId] = wallets;
    }

    for (var backupWallet in backup.wallets) {
      final backupId = backupWallet.id;
      // Remap profile_id
      if (backupWallet.profileId != null &&
          profileIdMap.containsKey(backupWallet.profileId)) {
        backupWallet.profileId = profileIdMap[backupWallet.profileId];
      } else {
        backupWallet.profileId = fallbackProfileId;
      }

      int? mappedWalletId;
      bool overwritePlaceholder = false;

      // Check if this is a default wallet and reuse the default wallet of
      // the same target profile. is_default is a per-profile flag, so the
      // single global default returned by getDefaultWallet() can belong to
      // another profile on a multi-profile device: reusing it would remap
      // this wallet's records into the wrong profile.
      if (backupWallet.isDefault) {
        final existingDefaultInProfile =
            (existingWalletsByProfile[backupWallet.profileId] ?? [])
                .where((w) => w.isDefault);
        if (existingDefaultInProfile.isNotEmpty) {
          final existingDefault = existingDefaultInProfile.first;
          mappedWalletId = existingDefault.id;
          // An unused placeholder may be replaced by the backup's data; a
          // wallet already referenced by device records in the same profile
          // is genuine user data and keeps its current values.
          if (await isPlaceholderWallet(existingDefault)) {
            overwritePlaceholder = true;
          }
        }
      }
      if (mappedWalletId == null) {
        // Check if a wallet with the same name exists in the same profile
        final existingInProfile =
            existingWalletsByProfile[backupWallet.profileId] ?? [];
        final match = existingInProfile.where(
          (w) => w.name.toLowerCase() == backupWallet.name.toLowerCase(),
        );
        if (match.isNotEmpty) {
          mappedWalletId = match.first.id;
        }
      }

      if (overwritePlaceholder && mappedWalletId != null) {
        walletsOverwritten++;
        await database.updateWallet(mappedWalletId, backupWallet);
        if (backupId != null) {
          walletIdMap[backupId] = mappedWalletId;
        }
      } else if (mappedWalletId != null) {
        // Reuse existing wallet
        walletsReused++;
        if (backupId != null) {
          walletIdMap[backupId] = mappedWalletId;
        }
      } else {
        // Insert without the old id so the DB auto-assigns a new one
        backupWallet.id = null;
        walletsCreated++;
        final newId = await database.addWallet(backupWallet);
        if (backupId != null) {
          walletIdMap[backupId] = newId;
        }
        // Add to existing list for subsequent duplicates in same profile
        final newWallet = await database.getWalletById(newId);
        if (newWallet != null) {
          existingWalletsByProfile
              .putIfAbsent(backupWallet.profileId, () => [])
              .add(newWallet);
        }
      }
    }

    // Records with no wallet mapping (old backups, missing wallet data, etc.)
    // fall back to the Default Wallet, which always exists.
    final defaultWallet = await database.getDefaultWallet();
    final fallbackWalletId = defaultWallet?.id;

    (int, int) transferWallets(int? sourceId, int destinationId) {
      final source = walletIdMap[sourceId];
      final destination = walletIdMap[destinationId];
      if (source == null || destination == null || source == destination) {
        throw const _UnresolvedBackupTransfer();
      }
      return (source, destination);
    }

    // Add categories
    var categoriesCreated = 0;
    var categoriesAlreadyPresent = 0;
    for (var backupCategory in backup.categories) {
      try {
        await database.addCategory(backupCategory);
        categoriesCreated++;
      } on ElementAlreadyExists {
        categoriesAlreadyPresent++;
      }
    }

    // Build a map of record id -> tags from the backup's tag associations.
    // Current backups reference records by uuid; backups written before the
    // uuid migration reference them by integer id, which is kept in the
    // string form of the same key.
    final recordIdToTags = <String, Set<String>>{};
    for (var assoc in backup.recordTagAssociations) {
      recordIdToTags
          .putIfAbsent(assoc.recordId, () => <String>{})
          .add(assoc.tagName);
    }
    _logger.info(
        'Restoring backup: ${backup.recordTagAssociations.length} tag associations '
        'across ${recordIdToTags.length} records');

    // Populate record.tags and remap wallet_id + profile_id
    for (var record in backup.records) {
      if (record == null) continue;
      final tagLookupId = record.id ?? record.legacyBackupId?.toString();
      if (tagLookupId != null && recordIdToTags.containsKey(tagLookupId)) {
        record.tags = recordIdToTags[tagLookupId]!;
      }
      // Remap profile_id from backup id to new db id
      if (record.profileId != null &&
          profileIdMap.containsKey(record.profileId)) {
        record.profileId = profileIdMap[record.profileId];
      } else {
        record.profileId = fallbackProfileId;
      }
      final transferDestination = record.transferWalletId;
      if (transferDestination != null) {
        final (source, destination) = transferWallets(
          record.walletId,
          transferDestination,
        );
        record.walletId = source;
        record.transferWalletId = destination;
      } else if (walletIdMap.containsKey(record.walletId)) {
        record.walletId = walletIdMap[record.walletId];
      } else if (fallbackWalletId != null) {
        record.walletId = fallbackWalletId;
      }
    }

    // Add records in batch. A record that already carries a uuid (current
    // backups) keeps it, so records already stored are skipped by identity
    // and identical records inside the backup are all restored. Backups
    // written before the uuid migration have integer ids: those records get
    // a new uuid and the content based duplicate check keeps repeat imports
    // from duplicating them.
    await database.addRecordsInBatch(backup.records, preserveIds: true);

    // Add recurrent patterns (remap profile_id)
    var patternsAdded = 0;
    var patternsSkipped = 0;
    for (var backupRecurrentPatterns in backup.recurrentRecordsPattern) {
      // Remap profile_id
      if (backupRecurrentPatterns.profileId != null &&
          profileIdMap.containsKey(backupRecurrentPatterns.profileId)) {
        backupRecurrentPatterns.profileId =
            profileIdMap[backupRecurrentPatterns.profileId];
      } else {
        backupRecurrentPatterns.profileId = fallbackProfileId;
      }
      final transferDestination = backupRecurrentPatterns.transferWalletId;
      if (transferDestination != null) {
        final (source, destination) = transferWallets(
          backupRecurrentPatterns.walletId,
          transferDestination,
        );
        backupRecurrentPatterns.walletId = source;
        backupRecurrentPatterns.transferWalletId = destination;
      } else if (walletIdMap.containsKey(backupRecurrentPatterns.walletId)) {
        backupRecurrentPatterns.walletId =
            walletIdMap[backupRecurrentPatterns.walletId];
      } else if (fallbackWalletId != null) {
        backupRecurrentPatterns.walletId = fallbackWalletId;
      }
      String? recurrentPatternId = backupRecurrentPatterns.id;
      if (await database.getRecurrentRecordPattern(recurrentPatternId) ==
          null) {
        await database.addRecurrentRecordPattern(backupRecurrentPatterns);
        patternsAdded++;
      } else {
        patternsSkipped++;
        _logger.debug(
          'Recurrent pattern with id $recurrentPatternId already exists, '
          'skipped',
        );
      }
    }

    // Add budgets after profiles have been remapped. Budget filters use
    // category names, so no category ID remapping is necessary.
    var budgetsAdded = 0;
    for (final backupBudget in backup.budgets) {
      if (backupBudget.profileId != null &&
          profileIdMap.containsKey(backupBudget.profileId)) {

        backupBudget.profileId = profileIdMap[backupBudget.profileId];
      } else {
        backupBudget.profileId = fallbackProfileId;
      }
      // Wallet filters are not valid while the Wallets feature is disabled.
      // Clear them on import so they cannot become active unexpectedly if
      // the feature is later enabled.
      if (!walletsEnabled) {
        backupBudget.walletIds = [];
      } else {
        // Budget wallet filters reference wallet IDs from the backup. Remap
        // them to the IDs assigned during wallet restore, just like records.
        backupBudget.walletIds = backupBudget.walletIds
            .map((walletId) => walletIdMap[walletId])
            .whereType<int>()
            .toList();
      }
      backupBudget.id = null;
      await database.addBudget(backupBudget);
      budgetsAdded++;
    }

    // Funds keep their ids, so the entries they paid stay linked. What this
    // device already has wins over the backup, like records do.
    final financeByProfile = <int, List<FinanceItem>>{};
    for (final item in backup.financeItems) {
      final profileId = profileIdMap[item.profileId] ?? fallbackProfileId;
      if (profileId == null) continue;
      financeByProfile.putIfAbsent(profileId, () => []).add(item);
    }
    for (final MapEntry(key: profileId, value: items)
        in financeByProfile.entries) {
      await database.changeFinance(
        FinanceChange(save: items, keepExisting: true),
        profileId: profileId,
      );
    }

    // Summary of what the import actually wrote: a restore that reports
    // success but changes nothing is otherwise invisible.
    _logger.info(
      'Import summary: profiles $profilesCreated created/$profilesReused '
      'reused, wallets $walletsCreated created/$walletsReused reused/'
      '$walletsOverwritten overwritten, categories $categoriesCreated '
      'created/$categoriesAlreadyPresent already present, patterns '
      '$patternsAdded added/$patternsSkipped skipped, budgets $budgetsAdded '
      'added',
    );
  }

  static void _loadRestoredCustomCurrencies(String? rawCurrencies) {
    if (rawCurrencies == null || rawCurrencies.isEmpty) {
      _logger.debug('No restored custom currency configuration to load');
      return;
    }
    try {
      final decoded = jsonDecode(rawCurrencies);
      if (decoded is! Map<String, dynamic>) {
        _logger.warning(
          'Skipping restored custom currencies: expected a JSON object',
        );
        return;
      }
      final config = UserCurrencyConfig.fromJson(decoded);
      var loaded = 0;
      for (final currency in config.currencies) {
        if (currency.isCustom) {
          CurrencyInfo.addCustomCurrency(
            CurrencyInfo(
              isoCode: currency.isoCode,
              name: currency.customName!,
              customSymbol: currency.customSymbol,
            ),
          );
          loaded++;
        }
      }
      _logger.info('Loaded $loaded custom currencies from backup');
    } catch (error, stackTrace) {
      _logger.handle(
        error,
        stackTrace,
        'Skipping malformed user currencies from backup',
      );
    }
  }

  /// Encrypts the given data using the provided password.
  static String encryptData(String data, String password) {
    final key = encrypt.Key.fromUtf8(
      password.padRight(32, '*').substring(0, 32),
    ); // Ensure the key length is 32 bytes
    final iv = encrypt.IV.fromLength(16); // AES uses a 16 bytes IV
    final encrypter = encrypt.Encrypter(encrypt.AES(key));
    final encrypted = encrypter.encrypt(data, iv: iv);

    // Combine IV and encrypted data
    final combined = Uint8List.fromList(iv.bytes + encrypted.bytes);
    return encrypt.Encrypted(combined)
        .base64; // Save the combined data as Base64
  }

  static String hashPassword(String password) {
    // Compute the SHA-256 hash of the password
    var bytes = utf8.encode(password); // Convert password to bytes
    var digest = sha256.convert(bytes); // Perform SHA-256 hash

    // Convert the digest to a string and take the first 32 characters
    return digest.toString().substring(0, 32);
  }

  static Future<bool> isEncrypted(File inputFile) async {
    String content;
    try {
      // Read the content of the file as a string
      content = await inputFile.readAsString();
    } catch (error, stackTrace) {
      // A file that cannot be read keeps being reported as encrypted, so the
      // behaviour is unchanged. It is logged because an unreadable file used to
      // be indistinguishable from an encrypted one.
      _logger.error(
        'Could not read ${inputFile.path}, assuming it is encrypted: $error\n'
        '$stackTrace',
      );
      return true;
    }

    try {
      // Try to parse the content as JSON
      jsonDecode(content);

      // If no exception is thrown, the file is valid JSON, so it is not encrypted
      return false;
    } catch (e) {
      // If there's an error (e.g., the content is not valid JSON), assume the file is encrypted
      _logger.debug(
        '${inputFile.path} is not valid JSON, assuming it is encrypted',
      );
      return true;
    }
  }

  /// Removes old backups stored in a SAF-managed custom folder. Documents
  /// whose modified date is unknown are kept: deleting them based on a
  /// missing timestamp would risk removing fresh backups.
  static Future<bool> _removeOldSafBackups(
    String safFolderUri,
    BackupRetentionPeriod retentionPeriod, {
    String? protectedFileName,
  }) async {
    if (retentionPeriod == BackupRetentionPeriod.ALWAYS) {
      return true;
    }

    final now = DateTime.now();
    final duration = retentionPeriod == BackupRetentionPeriod.WEEK
        ? Duration(days: 7)
        : Duration(days: 30);

    final files =
        (await BackupDirectoryService.listBackupFiles(safFolderUri))
            .where((file) => isOwnBackup(file.name))
            .toList()
          ..sort(
            (a, b) => (b.lastModifiedMs ?? 0).compareTo(a.lastModifiedMs ?? 0),
          );
    for (final file in files.skip(1)) {
      if (file.name == protectedFileName) continue;
      final modifiedMs = file.lastModifiedMs;
      if (modifiedMs == null || modifiedMs <= 0) {
        continue;
      }
      final modified = DateTime.fromMillisecondsSinceEpoch(modifiedMs);
      if (now.difference(modified) > duration) {
        try {
          _logger.debug("Deleting old backup: ${file.name}");
          await BackupDirectoryService.deleteBackupFile(
              safFolderUri, file.name);
        } catch (e, st) {
          _logger.handle(e, st, 'Failed to delete old backup: ${file.name}');
        }
      }
    }
    return true;
  }

  /// Decrypts the given data using the provided password.
  static String decryptData(String data, String password) {
    final key = encrypt.Key.fromUtf8(
      password.padRight(32, '*').substring(0, 32),
    ); // Ensure the key length is 32 bytes
    final encrypted = encrypt.Encrypted.fromBase64(data);

    // Extract IV and encrypted data
    final iv = encrypt.IV(
      Uint8List.fromList(encrypted.bytes.sublist(0, 16)),
    ); // First 16 bytes are the IV
    final encryptedData = encrypt.Encrypted(
      Uint8List.fromList(encrypted.bytes.sublist(16)),
    ); // Remaining bytes are the encrypted data

    final encrypter = encrypt.Encrypter(encrypt.AES(key));
    return encrypter.decrypt(encryptedData, iv: iv);
  }

  /// Removes old backup files based on the specified retention period.
  /// [retentionPeriod] - the retention period to determine which files to delete.
  /// [directory] - the directory where the backup files are stored.
  static Future<bool> removeOldBackups(
    BackupRetentionPeriod retentionPeriod,
    Directory directory, {
    String? protectedFileName,
  }) async {
    if (retentionPeriod == BackupRetentionPeriod.ALWAYS) return true;
    if (!await directory.exists()) return false;

    final cutoff = DateTime.now().subtract(
      Duration(days: retentionPeriod == BackupRetentionPeriod.WEEK ? 7 : 30),
    );
    final backups = <({File file, DateTime modified})>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is File && isOwnBackup(basename(entry.path))) {
        backups.add((file: entry, modified: await entry.lastModified()));
      }
    }
    backups.sort((a, b) => b.modified.compareTo(a.modified));
    for (final backup in backups.skip(1)) {
      if (basename(backup.file.path) == protectedFileName ||
          !backup.modified.isBefore(cutoff)) {
        continue;
      }
      try {
        await backup.file.delete();
      } on FileSystemException {
        _logger.warning('Could not remove an expired backup');
      }
    }
    return true;
  }

  /// Returns the date of the latest backup file in the DEFAULT_STORAGE_DIR.
  /// Looks for files that end with MANDATORY_BACKUP_SUFFIX
  /// and returns the modified date of the latest backup as String.
  /// Returns null if no backup file is found.
  static Future<String?> getStringDateLatestBackup() async {
    var dateLatestBackup = await getDateLatestBackup();
    if (dateLatestBackup == null) {
      return null;
    }
    final DateFormat formatter = DateFormat('yyyy-MM-dd HH:mm:ss');
    return formatter.format(dateLatestBackup);
  }

  /// Formatted date of the latest database copy, or null when there is none.
  static Future<String?> getStringDateLatestDatabaseCopy() async {
    var dateLatestCopy = await getDateLatestDatabaseCopy();
    if (dateLatestCopy == null) {
      return null;
    }
    final DateFormat formatter = DateFormat('yyyy-MM-dd HH:mm:ss');
    return formatter.format(dateLatestCopy);
  }

  /// Returns the date of the latest backup file in the backup directory.
  /// Looks for files that end with MANDATORY_BACKUP_SUFFIX
  /// and returns the modified date of the latest backup as DateTime.
  /// Returns null if no backup file is found.
  static Future<DateTime?> getDateLatestBackup() async {
    final safFolderUri = await _getActiveSafFolderUri();
    if (safFolderUri != null) {
      DateTime? latestModifiedDate;
      final files =
          await BackupDirectoryService.listBackupFiles(safFolderUri);
      for (final file in files) {
        if (!file.name.endsWith(MANDATORY_BACKUP_SUFFIX)) {
          continue;
        }
        final modifiedMs = file.lastModifiedMs;
        if (modifiedMs == null || modifiedMs <= 0) {
          continue;
        }
        final modified = DateTime.fromMillisecondsSinceEpoch(modifiedMs);
        if (latestModifiedDate == null || modified.isAfter(latestModifiedDate)) {
          latestModifiedDate = modified;
        }
      }
      return latestModifiedDate;
    }

    final backupDirPath = await getBackupDirectory();
    final backupDir = Directory(backupDirPath);

    // Check if the directory exists, return null if it doesn't exist
    if (!await backupDir.exists()) {
      return null;
    }

    // Get all files in the directory that end with "_oinkoin_backup"
    final backupFiles = backupDir.listSync().whereType<File>().where((file) {
      return file.path.endsWith(MANDATORY_BACKUP_SUFFIX);
    });

    // If no backup files found, return null
    if (backupFiles.isEmpty) {
      return null;
    }

    // Find the latest backup file based on the modified date
    DateTime? latestModifiedDate;

    for (final file in backupFiles) {
      final fileStat = file.statSync();
      if (latestModifiedDate == null ||
          fileStat.modified.isAfter(latestModifiedDate)) {
        latestModifiedDate = fileStat.modified;
      }
    }

    return latestModifiedDate;
  }
}
