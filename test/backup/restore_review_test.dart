import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/models/backup.dart';
import 'package:piggybank/models/profile.dart';
import 'package:piggybank/models/record-tag-association.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/wallet.dart';
import 'package:piggybank/services/restore-review.dart';

Backup _snapshot(
  int id,
  List<({String? id, double value})> movements, {
  String tag = 'reviewed, manually',
}) {
  return Backup(
    'synthetic.ledger',
    '1',
    '38',
    [],
    [
      for (final movement in movements)
        Record(
          movement.value,
          'Synthetic payment',
          null,
          DateTime.utc(2025, 2, 2),
          id: movement.id,
          timeZoneName: 'Etc/UTC',
          walletId: id,
          profileId: id,
        ),
    ],
    [],
    [
      for (final movement in movements)
        if (movement.id != null)
          RecordTagAssociation(recordId: movement.id!, tagName: tag),
    ],
    wallets: [Wallet('Cash', id: id, currency: 'TWD', profileId: id)],
    profiles: [Profile('Personal', id: id)],
  );
}

void main() {
  test(
    'reviews identified transactions without comparing database-local IDs',
    () {
      final local = _snapshot(1, [
        (id: 'same', value: -5),
        (id: 'conflict', value: -7),
      ]);
      final incoming = _snapshot(40, [
        (id: 'same', value: -5),
        (id: 'conflict', value: -8),
        (id: 'new', value: 100),
        (id: 'new', value: 100),
        (id: null, value: 120),
      ]);

      final review = RestoreReview.compare(incoming, local);
      expect(review.newRecords, 1);
      expect(review.identicalRecords, 1);
      expect(review.conflicts.single.fields, [RestoreRecordField.amount]);
      expect(review.conflicts.single.local.value, -7);
      expect(review.conflicts.single.incoming.value, -8);
      expect(review.repeatedIds, 1);
      expect(review.legacyRecords, 1);
    },
  );

  test(
    'revisions detect a change even while the same conflict field remains',
    () {
      final incoming = _snapshot(30, [(id: 'conflict', value: -8)]);
      final localOne = _snapshot(1, [(id: 'conflict', value: -7)]);
      final localTwo = _snapshot(1, [(id: 'conflict', value: -6)]);
      final before = RestoreReview.compare(incoming, localOne);
      final after = RestoreReview.compare(incoming, localTwo);
      expect(before.conflicts.single.fields, after.conflicts.single.fields);
      expect(before.revision, isNot(after.revision));
    },
  );

  test('compares original tag names and wallet currency', () {
    final incoming = _snapshot(30, [(id: 'conflict', value: -8)]);
    final local = _snapshot(1, [(id: 'conflict', value: -8)], tag: 'reviewed');
    local.wallets.single.currency = 'USD';
    expect(RestoreReview.compare(incoming, local).conflicts.single.fields, [
      RestoreRecordField.tags,
      RestoreRecordField.wallet,
    ]);
  });
}
