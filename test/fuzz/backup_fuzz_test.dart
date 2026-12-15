// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/backup.dart';
import 'package:worthly/src/model.dart';

import 'fuzz.dart';
import 'model_fuzz_test.dart' show randomAppData;

/// A backup that reads must also save again: no infinities or NaN slip in.
Future<void> decodeAndResave(List<int> bytes, {String? password}) async {
  final data = await onlyThrows<BackupException, AppData>(
    () => decodeBackup(bytes, password: password),
  );
  if (data != null) jsonEncode(data.toJson());
}

void main() {
  late List<int> plain;
  late List<int> locked;
  setUpAll(() async {
    final data = randomAppData(Random(1), entries: 3);
    plain = encodePlain(data);
    // Few iterations, so thousands of attempts stay fast. The file says
    // how many to use, so the reader does the same small amount of work.
    locked = await encodeEncrypted(data, 'pw', iterations: 10);
  });

  fuzz<List<int>>(
    'backup: mutated plain files fail only with BackupException',
    generate: (r) => Mutator(r).mutate(plain, maxSteps: 6),
    encode: (b) => b,
    check: decodeAndResave,
  );

  fuzz<List<int>>(
    'backup: mutated encrypted files fail only with BackupException',
    generate: (r) => Mutator(r).mutate(locked, maxSteps: 3),
    encode: (b) => b,
    check: (b) => decodeAndResave(b, password: 'pw'),
  );

  fuzz<Object?>(
    'backup: any value in any field of the encrypted header',
    generate: (r) {
      final w = jsonDecode(utf8.decode(locked)) as Map<String, dynamic>;
      final key = w.keys.elementAt(r.nextInt(w.length));
      final values = <Object?>[
        null,
        -1,
        0,
        1 << 40,
        1.5,
        'x',
        '',
        '!!',
        true,
        const <Object?>[],
        const <String, Object?>{},
        base64Encode(List.filled(r.nextInt(64), 7)),
      ];
      w[key] = values[r.nextInt(values.length)];
      return w;
    },
    encode: (w) => utf8.encode(jsonEncode(w)),
    check: (w) => decodeAndResave(utf8.encode(jsonEncode(w)), password: 'pw'),
  );
}
