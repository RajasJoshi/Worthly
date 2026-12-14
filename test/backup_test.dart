// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:worthly/src/backup.dart';
import 'package:worthly/src/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final data = AppData(
    settings: const Settings(homeCurrency: 'EUR'),
    entries: [
      entry(DateTime(2026, 3, 1), const [
        Item(
          name: 'Flat',
          currency: 'EUR',
          value: 250000,
          type: AssetClass.property,
        ),
      ]),
    ],
  );

  test('plain backups round-trip', () async {
    final bytes = encodePlain(data);
    expect(isEncrypted(bytes), isFalse);
    final back = await decodeBackup(bytes);
    expect(back.entries.single.items.single.name, 'Flat');
    expect(back.entries.single.items.single.type, AssetClass.property);
  });

  test('encrypted backups need the right password', () async {
    final bytes = await encodeEncrypted(
      data,
      'correct horse',
      iterations: 1000,
    );
    expect(isEncrypted(bytes), isTrue);
    expect(utf8.decode(bytes), isNot(contains('Flat')));

    final back = await decodeBackup(bytes, password: 'correct horse');
    expect(back.settings.homeCurrency, 'EUR');
    expect(back.entries.single.items.single.type, AssetClass.property);

    await expectLater(
      decodeBackup(bytes, password: 'wrong'),
      throwsA(
        isA<BackupException>().having(
          (e) => e.wrongPassword,
          'wrongPassword',
          isTrue,
        ),
      ),
    );
    await expectLater(decodeBackup(bytes), throwsA(isA<BackupException>()));
  });

  test('tampered files are rejected', () async {
    final bytes = await encodeEncrypted(data, 'pw', iterations: 1000);
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final cipher = base64Decode(json['data'] as String);
    cipher[0] ^= 1;
    json['data'] = base64Encode(cipher);
    await expectLater(
      decodeBackup(utf8.encode(jsonEncode(json)), password: 'pw'),
      throwsA(isA<BackupException>()),
    );
  });

  test('other files are not backups', () async {
    await expectLater(
      decodeBackup(utf8.encode('{"a":1}')),
      throwsA(isA<BackupException>()),
    );
    await expectLater(decodeBackup([1, 2, 3]), throwsA(isA<BackupException>()));
  });

  test('restore preview counts what would be lost', () {
    final here = AppData(
      entries: [
        entry(DateTime(2026, 3, 1), const []),
        entry(DateTime(2026, 4, 1), const []),
      ],
    );
    final p = RestorePreview(data, here);
    expect(p.backupEntries, 1);
    expect(p.currentEntries, 2);
    expect(p.willBeLost, [DateTime(2026, 4, 1)]);
  });

  test('file names carry the date', () {
    expect(
      backupFileName(DateTime(2026, 12, 1)),
      'worthly-backup-2026-12-01.json',
    );
    expect(
      backupFileName(DateTime(2026, 12, 1), encrypted: true),
      'worthly-backup-2026-12-01.locked.json',
    );
  });
}
