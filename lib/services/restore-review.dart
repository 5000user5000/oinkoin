import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:piggybank/models/backup.dart';
import 'package:piggybank/models/record.dart';

enum RestoreRecordField {
  title,
  amount,
  date,
  notes,
  category,
  tags,
  wallet,
  transfer,
  profile,
  recurrence,
}

class RestoreRecordConflict {
  final Record incoming;
  final Record local;
  final List<RestoreRecordField> fields;

  const RestoreRecordConflict(this.incoming, this.local, this.fields);
}

class RestoreReview {
  final int newRecords;
  final int identicalRecords;
  final int legacyRecords;
  final int repeatedIds;
  final List<RestoreRecordConflict> conflicts;

  /// In-memory fingerprint of the compared source and current local rows.
  final String revision;

  const RestoreReview._({
    required this.newRecords,
    required this.identicalRecords,
    required this.legacyRecords,
    required this.repeatedIds,
    required this.conflicts,
    required this.revision,
  });

  static RestoreReview compare(Backup incoming, Backup local) {
    final source = _RecordFields(incoming);
    final current = _RecordFields(local);
    final localRecords = {
      for (final record in local.records.whereType<Record>()) record.id: record,
    };
    final seenIds = <String>{};
    final conflicts = <RestoreRecordConflict>[];
    final revisions = <Object?>[];
    var newRecords = 0;
    var identicalRecords = 0;
    var legacyRecords = 0;
    var repeatedIds = 0;

    for (final record in incoming.records.whereType<Record>()) {
      final id = record.id;
      if (id == null) {
        legacyRecords++;
        continue;
      }
      if (!seenIds.add(id)) {
        repeatedIds++;
        continue;
      }
      final candidate = localRecords[id];
      final incomingFields = source.values(record);
      final localFields = candidate == null ? null : current.values(candidate);
      revisions.add([
        id,
        incomingFields,
        localFields,
        if (candidate != null)
          [candidate.profileId, candidate.walletId, candidate.transferWalletId],
      ]);
      if (candidate == null || localFields == null) {
        newRecords++;
        continue;
      }

      final differences = [
        for (final field in RestoreRecordField.values)
          if (!listEquals(
            incomingFields[field.index],
            localFields[field.index],
          ))
            field,
      ];
      if (differences.isEmpty) {
        identicalRecords++;
      } else {
        conflicts.add(RestoreRecordConflict(record, candidate, differences));
      }
    }

    return RestoreReview._(
      newRecords: newRecords,
      identicalRecords: identicalRecords,
      legacyRecords: legacyRecords,
      repeatedIds: repeatedIds,
      conflicts: List.unmodifiable(conflicts),
      revision: sha256.convert(utf8.encode(jsonEncode(revisions))).toString(),
    );
  }
}

/// The database IDs of wallets and profiles can change during restore.
/// Compare the ledger and wallet attributes carried by each snapshot.
class _RecordFields {
  final _profiles = <int?, List<Object?>>{};
  final _wallets = <int?, List<Object?>>{};
  final Map<String, Set<String>> _tags = {};

  _RecordFields(Backup backup) {
    for (final profile in backup.profiles) {
      _profiles[profile.id] = [
        profile.isDefault ? null : profile.name,
        profile.isDefault,
      ];
    }
    for (final wallet in backup.wallets) {
      _wallets[wallet.id] = [
        wallet.name,
        wallet.currency,
        wallet.isDefault,
        ..._reference(_profiles, wallet.profileId),
      ];
    }
    for (final association in backup.recordTagAssociations) {
      (_tags[association.recordId] ??= {}).add(association.tagName);
    }
  }

  List<Object?> _reference(Map<int?, List<Object?>> values, int? id) =>
      id == null ? const [null] : values[id] ?? ['unresolved', id];

  // Keep the field order aligned with RestoreRecordField.
  List<List<Object?>> values(Record record) => [
    [record.title],
    [record.value],
    [record.utcDateTime.millisecondsSinceEpoch, record.timeZoneName],
    [record.description],
    [record.category?.name, record.category?.categoryType?.index],
    (_tags[record.id] ?? record.tags).toList()..sort(),
    _reference(_wallets, record.walletId),
    [..._reference(_wallets, record.transferWalletId), record.transferValue],
    _reference(_profiles, record.profileId),
    [record.recurrencePatternId],
  ];
}
