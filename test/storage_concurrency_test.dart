// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/storage.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('wl_save'));
  tearDown(() async => dir.delete(recursive: true));

  AppData withHome(String code) =>
      AppData(settings: Settings(homeCurrency: code));

  test('quick changes in a row all save, and the last one wins', () async {
    final s = FileStorage(dir);
    // Settings toggles save without waiting, so saves can overlap.
    await Future.wait([
      for (final code in ['USD', 'EUR', 'INR', 'GBP', 'JPY'])
        s.save(withHome(code)),
    ]);
    expect((await s.load())!.settings.homeCurrency, 'JPY');
    expect(File('${s.file.path}.tmp').existsSync(), isFalse);
  });

  test('a failed save does not stop later ones', () async {
    final s = FileStorage(dir);
    // A folder where the temporary file should go makes the write fail.
    final blocker = Directory('${s.file.path}.tmp')..createSync();
    final failed = s.save(withHome('USD'));
    await expectLater(failed, throwsA(isA<FileSystemException>()));
    blocker.deleteSync();
    await s.save(withHome('EUR'));
    expect((await s.load())!.settings.homeCurrency, 'EUR');
  });
}
