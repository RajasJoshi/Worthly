// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:worthly/src/model.dart';
import 'package:worthly/src/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('at_test'));
  tearDown(() async => dir.delete(recursive: true));

  test('first run has no data, then saves and loads', () async {
    final s = FileStorage(dir);
    expect(await s.load(), isNull);
    await s.save(
      const Settings(homeCurrency: 'INR').let((st) => AppData(settings: st)),
    );
    final back = await s.load();
    expect(back!.settings.homeCurrency, 'INR');
    expect(File('${s.file.path}.tmp').existsSync(), isFalse);
  });

  test('a damaged file is reported, not replaced', () async {
    final s = FileStorage(dir);
    await s.file.writeAsString('{broken');
    await expectLater(s.load(), throwsA(isA<StorageException>()));
    expect(await s.file.readAsString(), '{broken');
  });

  test('copies are kept beside the data', () async {
    final s = FileStorage(dir);
    final path = await s.saveCopy(AppData(), 'before-restore');
    expect(File(path).existsSync(), isTrue);
    expect(path, contains('before-restore-'));
  });
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
