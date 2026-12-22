import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:piggybank/models/backup.dart';
import 'package:uuid/uuid.dart';

/// A validated backup that can be previewed and then restored without reopening
/// a file that may have changed after preview.
class PreparedLocalBackup {
  final Map<String, dynamic> _payload;
  final Backup data;
  final bool hasChecksum;
  final DateTime? createdAt;

  PreparedLocalBackup._(this._payload, this.hasChecksum, this.createdAt)
    : data = Backup.fromMap(_payload);

  /// Merge remaps IDs. Each restore attempt must start with the source IDs.
  Backup newRestoreData() => Backup.fromMap(_payload);
}

class LocalBackupFormat {
  static const _metadataKey = 'astra_backup';
  static const version = 1;

  static String encode(Backup backup) {
    final content = backup.toMap();
    final metadata = <String, Object>{
      'format_version': version,
      'backup_id': Uuid().v4(),
      'record_count': backup.records.length,
    };
    content[_metadataKey] = metadata;
    final checksum = _checksum(content);
    content[_metadataKey] = {...metadata, 'sha256': checksum};
    return jsonEncode(content);
  }

  static PreparedLocalBackup decode(String content) {
    final payload = jsonDecode(content);
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON backup object');
    }
    final hasChecksum = payload.containsKey(_metadataKey);
    if (hasChecksum) {
      final metadata = payload[_metadataKey];
      if (metadata is! Map<String, dynamic> ||
          metadata['format_version'] != version) {
        throw const FormatException('Unsupported backup format');
      }
      final id = metadata['backup_id'];
      final records = payload['records'];
      if (id is! String ||
          id.isEmpty ||
          records is! List ||
          metadata['record_count'] != records.length) {
        throw const FormatException('Invalid backup metadata');
      }
      final expected = metadata['sha256'];
      final withoutChecksum = {
        ...payload,
        _metadataKey: {...metadata}..remove('sha256'),
      };
      if (expected != _checksum(withoutChecksum)) {
        throw const FormatException('Backup checksum does not match');
      }
    } else if (![
      'records',
      'categories',
      'recurrent_record_patterns',
      'record_tag_associations',
      'profiles',
      'wallets',
      'budgets',
      'finance_items',
    ].any((key) => payload[key] is List)) {
      throw const FormatException('No recognized backup data');
    }

    final rawCreatedAt = payload['created_at'];
    final createdAt =
        rawCreatedAt is int &&
            rawCreatedAt >= 0 &&
            rawCreatedAt <= 8640000000000000
        ? DateTime.fromMillisecondsSinceEpoch(rawCreatedAt, isUtc: true)
        : null;
    return PreparedLocalBackup._(payload, hasChecksum, createdAt);
  }

  static String _checksum(Map<String, dynamic> payload) =>
      sha256.convert(utf8.encode(jsonEncode(_orderKeys(payload)))).toString();

  static Object? _orderKeys(Object? value) {
    if (value is Map<String, dynamic>) {
      final keys = value.keys.toList()..sort();
      return {for (final key in keys) key: _orderKeys(value[key])};
    }
    if (value is List) return value.map(_orderKeys).toList();
    return value;
  }
}
