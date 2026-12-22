import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/services/backup-service.dart';
import 'package:piggybank/settings/backup-retention-period.dart';

void main() {
  bool due(DateTime? latest, BackupFrequency frequency) =>
      BackupService.isBackupDue(latest, DateTime(2026, 3, 1, 8), frequency);

  test('a backup is due by calendar day, week and month', () {
    expect(due(null, BackupFrequency.monthly), isTrue);
    expect(due(DateTime(2026, 3, 1, 0, 5), BackupFrequency.daily), isFalse);
    expect(due(DateTime(2026, 2, 28, 23, 50), BackupFrequency.daily), isTrue);
    expect(due(DateTime(2026, 2, 23), BackupFrequency.weekly), isFalse);
    expect(due(DateTime(2026, 2, 22, 23), BackupFrequency.weekly), isTrue);
    expect(due(DateTime(2026, 2, 28), BackupFrequency.monthly), isTrue);
    expect(due(DateTime(2026, 3, 1), BackupFrequency.monthly), isFalse);
    expect(due(DateTime(2030), BackupFrequency.monthly), isTrue,
        reason: 'the clock was set back');
  });

  test('cleanup recognizes only names the app generates', () {
    const id = '6fa459ea-ee8a-3ca4-894e-db77e160355e';
    expect(BackupService.isOwnBackup('pro_${id}_obackup.json'), isTrue);
    expect(
      BackupService.isOwnBackup('pro_1.23.0_2026-01-02T03-04-05_${id}_obackup.json'),
      isTrue,
    );
    for (final name in [
      'obackup.json',
      'keep_obackup.json',
      'pro_${id}_obackup.json.bak',
      '../pro_${id}_obackup.json',
      '$id.json',
    ]) {
      expect(BackupService.isOwnBackup(name), isFalse, reason: name);
    }
  });
}
