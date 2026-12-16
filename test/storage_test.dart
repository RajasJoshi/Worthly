// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:worthly/src/model.dart';
import 'package:worthly/src/owner_only.dart';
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

  test('keeps only the newest copies of each kind', () async {
    final s = FileStorage(dir);
    for (var year = 2018; year < 2024; year++) {
      File('${dir.path}/before-restore-$year-01-01T10-00-00.json')
          .writeAsStringSync('{}');
    }
    // Files that only look a bit like copies are left alone.
    final others = [
      File('${dir.path}/before-restore-notes.json'),
      File('${dir.path}/before-restore-2019-01-01T10-00-00.json.bak'),
      File('${dir.path}/other-2019-01-01T10-00-00.json'),
    ];
    for (final f in others) {
      f.writeAsStringSync('keep');
    }

    final newest = await s.saveCopy(AppData(), 'before-restore');

    final left = [
      for (final e in dir.listSync())
        if (e.path.endsWith('.json') &&
            e.uri.pathSegments.last.startsWith('before-restore-2'))
          e.uri.pathSegments.last,
    ]..sort();
    expect(left, hasLength(FileStorage.keptCopies));
    expect(left.last, newest.split('/').last);
    // The two oldest went.
    expect(left.first, startsWith('before-restore-2020-'));
    for (final f in others) {
      expect(f.readAsStringSync(), 'keep');
    }
  });

  group('owner-only files', () {
    int mode(String path) => FileStat.statSync(path).mode & 0x1FF;
    const folderOnly = 0x1C0; // 0700
    const fileOnly = 0x180; // 0600

    void chmod(String mode, String path) {
      final r = Process.runSync('chmod', [mode, path]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    test('saving makes the folder and file owner-only', () async {
      final s = FileStorage(Directory('${dir.path}/app'));
      await s.save(AppData());
      expect(mode(s.directory.path), folderOnly);
      expect(mode(s.file.path), fileOnly);
    });

    test('copies are owner-only', () async {
      final s = FileStorage(dir);
      final path = await s.saveCopy(AppData(), 'before-restore');
      expect(mode(path), fileOnly);
    });

    test('files left readable by older versions are closed up', () async {
      final s = FileStorage(dir);
      await s.save(AppData());
      chmod('755', dir.path);
      chmod('644', s.file.path);
      final leftover = File('${s.file.path}.tmp')..writeAsStringSync('');
      chmod('644', leftover.path);

      await s.load();
      expect(mode(dir.path), folderOnly);
      expect(mode(s.file.path), fileOnly);

      // A temporary file left behind by a crash is closed up too before
      // the next save writes into it.
      await s.save(AppData());
      expect(mode(s.file.path), fileOnly);
    });
  }, skip: ownerOnlySupported ? false : 'No Unix file modes here');
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
