// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/backup.dart';
import 'package:worthly/src/model.dart';

import 'helpers.dart';

AppData sample() => AppData(
  settings: const Settings(homeCurrency: 'USD'),
  entries: [
    entry(DateTime(2026, 11, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1000),
    ], id: 'a'),
    entry(DateTime(2026, 12, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1250.5),
      Item(name: 'Card', currency: 'USD', value: 200, owed: true),
    ], id: 'b'),
  ],
);

/// A cheap key, so tests don't spend seconds on key rounds.
Future<BackupKey> testKey([String password = 'correct horse']) =>
    BackupKey.derive(password, iterations: 1000, random: Random(1));

void main() {
  group('backup key', () {
    test('a file locked with a kept key opens with the password', () async {
      final key = await testKey();
      final bytes = await encodeWithKey(sample(), key);
      expect(isEncrypted(bytes), isTrue);
      final back = await decodeBackup(bytes, password: 'correct horse');
      expect(backupContent(back), backupContent(sample()));
      final viaKey = await decodeBackup(bytes, key: key);
      expect(viaKey.entries, hasLength(2));
    });

    test('each file gets its own nonce', () async {
      final key = await testKey();
      Map<String, dynamic> read(List<int> b) =>
          jsonDecode(utf8.decode(b)) as Map<String, dynamic>;
      final a = read(await encodeWithKey(sample(), key));
      final b = read(await encodeWithKey(sample(), key));
      expect(a['nonce'], isNot(b['nonce']));
      expect(a['salt'], b['salt']);
    });

    test('a key from another password is refused', () async {
      final bytes = await encodeWithKey(sample(), await testKey());
      final other = await BackupKey.derive(
        'another one',
        iterations: 1000,
        random: Random(2),
      );
      await expectLater(
        decodeBackup(bytes, key: other),
        throwsA(
          isA<BackupException>().having(
            (e) => e.wrongPassword,
            'wrongPassword',
            isTrue,
          ),
        ),
      );
    });

    test('a key with the same salt but wrong bytes fails', () async {
      final key = await testKey();
      final bytes = await encodeWithKey(sample(), key);
      final bad = BackupKey(
        salt: key.salt,
        iterations: key.iterations,
        key: List.filled(32, 7),
      );
      await expectLater(
        decodeBackup(bytes, key: bad),
        throwsA(isA<BackupException>()),
      );
    });

    test('is saved and read as JSON, and bad JSON gives no key', () async {
      final key = await testKey();
      final back = BackupKey.fromJson(jsonDecode(jsonEncode(key.toJson())))!;
      expect(back.salt, key.salt);
      expect(back.key, key.key);
      expect(back.iterations, 1000);
      expect(BackupKey.fromJson(null), isNull);
      expect(BackupKey.fromJson({'kdf': 'md5'}), isNull);
      expect(
        BackupKey.fromJson({...key.toJson(), 'iterations': maxIterations + 1}),
        isNull,
      );
      expect(BackupKey.fromJson({...key.toJson(), 'key': 'AAAA'}), isNull);
    });

    test('encodeEncrypted still opens with the password', () async {
      final bytes = await encodeEncrypted(sample(), 'pw-12345', iterations: 10);
      final back = await decodeBackup(bytes, password: 'pw-12345');
      expect(back.entries, hasLength(2));
    });
  });

  group('restore check', () {
    test('passes for a backup of the same data', () async {
      expect(await checkBackup(encodePlain(sample()), sample()), isNull);
      final key = await testKey();
      expect(
        await checkBackup(
          await encodeWithKey(sample(), key),
          sample(),
          key: key,
        ),
        isNull,
      );
    });

    test('fails when the data differs', () async {
      final other = sample().copyWith(
        entries: sample().entries.take(1).toList(),
      );
      expect(
        await checkBackup(encodePlain(other), sample()),
        contains('differently'),
      );
    });

    test('fails for a damaged or cut-off file', () async {
      final bytes = encodePlain(sample());
      expect(
        await checkBackup(bytes.sublist(0, bytes.length ~/ 2), sample()),
        isNotNull,
      );
      final key = await testKey();
      final locked = await encodeWithKey(sample(), key);
      final w = jsonDecode(utf8.decode(locked)) as Map<String, dynamic>;
      final data = base64Decode(w['data'] as String);
      data[0] ^= 1;
      w['data'] = base64Encode(data);
      expect(
        await checkBackup(utf8.encode(jsonEncode(w)), sample(), key: key),
        isNotNull,
      );
    });
  });
}
