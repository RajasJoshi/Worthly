// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/auto_backup.dart';
import 'package:worthly/src/backup.dart';
import 'package:worthly/src/backup_folders.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';

import 'helpers.dart';

const folder = BackupFolder(id: '/cloud/Worthly', name: 'Worthly');

AppData sample({DateTime? changedAt}) => AppData(
  settings: const Settings(homeCurrency: 'USD'),
  changedAt: changedAt,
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

class Clock {
  DateTime now = DateTime(2026, 12, 14, 10);
  DateTime call() => now;
}

AppState autoState({
  AppData? data,
  MemoryBackupFolders? folders,
  MemoryBackupKeyStore? keys,
  MemoryStorage? storage,
  Clock? clock,
}) {
  final c = clock ?? Clock();
  return AppState(
    storage: storage ?? MemoryStorage(data),
    rates: RateSource(client: fakeRates()),
    device: FakeDevice(),
    backups: AutoBackups(
      folders: folders ?? MemoryBackupFolders(),
      keys: keys ?? MemoryBackupKeyStore(),
    ),
    autoBackupDelay: Duration.zero,
    clock: c.call,
  );
}

void main() {
  group('restore check', () {
    test('ignores notes about backups themselves', () async {
      final later = sample().copyWith(
        settings: sample().settings.copyWith(
          lastBackupAt: DateTime(2026, 12, 20),
          backupStatus: BackupStatus(at: DateTime(2026, 12, 20), file: 'x'),
        ),
      );
      expect(await checkBackup(encodePlain(sample()), later), isNull);
    });
  });

  group('settings', () {
    test('automatic backup settings are saved and read', () {
      final s = Settings(
        autoBackup: true,
        backupFolder: const BackupFolder(id: 'content://x', name: 'Backups'),
        backupStatus: BackupStatus(
          at: DateTime(2026, 12, 24, 9, 30),
          file: 'worthly-auto-2026-12-24.json',
        ),
      );
      final back = Settings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.autoBackup, isTrue);
      expect(back.backupFolder, s.backupFolder);
      expect(back.backupStatus!.at, DateTime(2026, 12, 24, 9, 30));
      expect(back.backupStatus!.ok, isTrue);
    });

    test('files from before 1.5 have automatic backups off', () {
      final s = Settings.fromJson({'homeCurrency': 'USD'});
      expect(s.autoBackup, isFalse);
      expect(s.backupFolder, isNull);
      expect(s.backupStatus, isNull);
      expect(const Settings().toJson().containsKey('autoBackup'), isFalse);
    });

    test('bad folder or status values are left out', () {
      final s = Settings.fromJson({
        'autoBackup': true,
        'backupFolder': {'id': '', 'name': 'x'},
        'backupStatus': {'at': 'yesterday'},
      });
      expect(s.backupFolder, isNull);
      expect(s.backupStatus, isNull);
    });
  });

  group('AutoBackups', () {
    late MemoryBackupFolders folders;
    late MemoryBackupKeyStore keys;
    late AutoBackups auto;
    final now = DateTime(2026, 12, 14, 10);

    setUp(() {
      folders = MemoryBackupFolders();
      keys = MemoryBackupKeyStore();
      auto = AutoBackups(folders: folders, keys: keys);
    });

    test('writes a day file and checks it', () async {
      final status = await auto.run(sample(), folder, now);
      expect(status.ok, isTrue);
      expect(status.file, 'worthly-auto-2026-12-14.json');
      final bytes = folders.files[folder.id]!['worthly-auto-2026-12-14.json']!;
      expect(isEncrypted(bytes), isFalse);
    });

    test('locks the file with a kept key', () async {
      keys.key = await testKey();
      final status = await auto.run(sample(), folder, now);
      expect(status.ok, isTrue);
      expect(status.file, 'worthly-auto-2026-12-14.locked.json');
      final bytes = folders.files[folder.id]![status.file]!;
      final back = await decodeBackup(bytes, password: 'correct horse');
      expect(back.entries, hasLength(2));
    });

    test('a file that reads back wrong fails the check', () async {
      folders.readBack = Uint8List.fromList(utf8.encode('{"format":"x"}'));
      final status = await auto.run(sample(), folder, now);
      expect(status.ok, isFalse);
      expect(status.problem, isNotNull);
    });

    test('a file that is gone after writing fails the check', () async {
      final f = _VanishingFolders();
      final status = await AutoBackups(
        folders: f,
        keys: keys,
      ).run(sample(), folder, now);
      expect(status.problem, contains("couldn't be read back"));
    });

    test('a folder that refuses the write is a problem', () async {
      folders.writeError = const BackupFolderException(
        'Pick it again.',
        gone: true,
      );
      final status = await auto.run(sample(), folder, now);
      expect(status.problem, 'Pick it again.');
      folders.writeError = const FileSystemException('full');
      final again = await auto.run(sample(), folder, now);
      expect(again.problem, contains("Couldn't write to Worthly"));
    });

    test('keeps the newest ten days and leaves other files alone', () async {
      final files = folders.files[folder.id] = {};
      for (var d = 1; d <= 12; d++) {
        files[autoBackupName(DateTime(2026, 12, d))] = Uint8List(1);
      }
      files['worthly-backup-2026-11-01.json'] = Uint8List(1);
      files['notes.txt'] = Uint8List(1);
      files['worthly-auto-2026-12-14.locked.json'] = Uint8List(1);
      await auto.run(sample(), folder, now);
      final names = files.keys.toSet();
      expect(names, contains('worthly-auto-2026-12-14.json'));
      // The other kind of file for the same day goes.
      expect(names, isNot(contains('worthly-auto-2026-12-14.locked.json')));
      expect(names, contains('worthly-backup-2026-11-01.json'));
      expect(names, contains('notes.txt'));
      final auto10 = names.where(isAutoBackupName).toList()..sort();
      expect(auto10, hasLength(AutoBackups.kept));
      expect(auto10.first, 'worthly-auto-2026-12-04.json');
    });

    test('a failed check deletes nothing', () async {
      final files = folders.files[folder.id] = {};
      for (var d = 1; d <= 12; d++) {
        files[autoBackupName(DateTime(2026, 12, d))] = Uint8List(1);
      }
      folders.readBack = Uint8List(0);
      await auto.run(sample(), folder, now);
      expect(files.keys.where(isAutoBackupName), hasLength(13));
    });

    test('checks the newest backup in the folder', () async {
      expect(
        (await auto.checkLatest(sample(), folder, now)).problem,
        contains('no automatic backup'),
      );
      await auto.run(sample(), folder, DateTime(2026, 12, 10));
      folders.files[folder.id]!['worthly-auto-2026-12-01.json'] = Uint8List(0);
      final ok = await auto.checkLatest(sample(), folder, now);
      expect(ok.ok, isTrue);
      expect(ok.file, 'worthly-auto-2026-12-10.json');
      final changed = sample().copyWith(entries: const []);
      expect((await auto.checkLatest(changed, folder, now)).ok, isFalse);
    });

    test('names', () {
      expect(isAutoBackupName('worthly-auto-2026-01-02.json'), isTrue);
      expect(isAutoBackupName('worthly-auto-2026-01-02.locked.json'), isTrue);
      expect(isAutoBackupName('worthly-auto-2026-01-02.json.tmp'), isFalse);
      expect(isAutoBackupName('Worthly-auto-2026-01-02.json'), isFalse);
      expect(
        autoBackupName(DateTime(2026, 3, 4), locked: true),
        'worthly-auto-2026-03-04.locked.json',
      );
    });
  });

  group('AppState', () {
    test('turning on backs up at once, and marks the data backed up', () async {
      final folders = MemoryBackupFolders();
      final state = autoState(data: sample(), folders: folders);
      await state.init();
      expect(state.autoBackupOn, isFalse);
      final status = await state.setAutoBackup(true, folder: folder);
      expect(status!.ok, isTrue);
      expect(state.autoBackupOn, isTrue);
      expect(state.settings.backupStatus!.file, 'worthly-auto-2026-12-14.json');
      expect(state.settings.lastBackupAt, DateTime(2026, 12, 14, 10));
      expect(state.data.needsBackup, isFalse);
      expect(state.autoBackupProblem, isNull);
    });

    test('a change makes a new backup soon after', () async {
      final folders = MemoryBackupFolders();
      final clock = Clock();
      final state = autoState(data: sample(), folders: folders, clock: clock);
      await state.init();
      await state.setAutoBackup(true, folder: folder);
      clock.now = DateTime(2026, 12, 15, 9);
      await state.saveEntry(
        entry(DateTime(2026, 12, 15), const [
          Item(name: 'Cash', currency: 'USD', value: 1300),
        ]),
      );
      await state.backupsIdle;
      final name = 'worthly-auto-2026-12-15.json';
      final back = await decodeBackup(folders.files[folder.id]![name]!);
      expect(back.entries, hasLength(3));
      expect(state.settings.backupStatus!.file, name);
      expect(state.autoBackupBehind, isFalse);
    });

    test('a failed backup is shown, and trying again clears it', () async {
      final folders = MemoryBackupFolders();
      final state = autoState(
        data: sample(changedAt: DateTime(2026, 12, 14, 9)),
        folders: folders,
      );
      await state.init();
      folders.writeError = const BackupFolderException('No space.');
      await state.setAutoBackup(true, folder: folder);
      expect(state.autoBackupProblem, 'No space.');
      expect(state.data.needsBackup, isTrue);
      folders.writeError = null;
      expect((await state.backUpNow())!.ok, isTrue);
      expect(state.autoBackupProblem, isNull);
    });

    test('locks backups with the password, and can unlock them', () async {
      final folders = MemoryBackupFolders();
      final keys = MemoryBackupKeyStore();
      final state = autoState(data: sample(), folders: folders, keys: keys);
      await state.init();
      keys.key = await testKey();
      await state.setAutoBackup(true, folder: folder);
      expect(await state.autoBackupLocked(), isTrue);
      expect(
        state.settings.backupStatus!.file,
        'worthly-auto-2026-12-14.locked.json',
      );
      await state.setBackupPassword(null);
      await state.backUpNow();
      expect(await state.autoBackupLocked(), isFalse);
      expect(folders.files[folder.id]!.keys, ['worthly-auto-2026-12-14.json']);
    });

    test('turning off keeps the folder for next time', () async {
      final folders = MemoryBackupFolders();
      final state = autoState(data: sample(), folders: folders);
      await state.init();
      await state.setAutoBackup(true, folder: folder);
      await state.setAutoBackup(false);
      expect(state.autoBackupOn, isFalse);
      expect(state.settings.backupFolder, folder);
      await state.saveEntry(
        entry(DateTime(2026, 12, 16), const [
          Item(name: 'Cash', currency: 'USD', value: 1),
        ]),
      );
      await state.backupsIdle;
      expect(folders.files[folder.id]!.keys, ['worthly-auto-2026-12-14.json']);
      await state.setAutoBackup(true);
      expect(state.settings.backupStatus!.ok, isTrue);
    });

    test('a new folder gives back the old one and starts fresh', () async {
      final folders = MemoryBackupFolders();
      final state = autoState(data: sample(), folders: folders);
      await state.init();
      await state.setAutoBackup(true, folder: folder);
      const other = BackupFolder(id: '/other', name: 'Other');
      await state.setAutoBackup(true, folder: other);
      expect(folders.released, [folder]);
      expect(folders.files['/other'], isNotEmpty);
      expect(state.settings.backupFolder, other);
    });

    test('on opening, backs up what changed since the last one', () async {
      final folders = MemoryBackupFolders();
      final data = sample(changedAt: DateTime(2026, 12, 14, 9)).copyWith(
        settings: Settings(
          homeCurrency: 'USD',
          autoBackup: true,
          backupFolder: folder,
          backupStatus: BackupStatus(
            at: DateTime(2026, 12, 13),
            file: 'worthly-auto-2026-12-13.json',
          ),
        ),
      );
      final state = autoState(data: data, folders: folders);
      await state.init();
      await state.backupsIdle;
      expect(folders.files[folder.id]!.keys, ['worthly-auto-2026-12-14.json']);
      expect(state.settings.backupStatus!.ok, isTrue);
    });

    test('on opening with nothing new, checks the newest backup', () async {
      final folders = MemoryBackupFolders();
      final data = sample(changedAt: DateTime(2026, 12, 12)).copyWith(
        settings: Settings(
          homeCurrency: 'USD',
          autoBackup: true,
          backupFolder: folder,
          backupStatus: BackupStatus(
            at: DateTime(2026, 12, 13),
            file: 'worthly-auto-2026-12-13.json',
          ),
        ),
      );
      folders.files[folder.id] = {
        'worthly-auto-2026-12-13.json': encodePlain(data),
      };
      final state = autoState(data: data, folders: folders);
      await state.init();
      await state.backupsIdle;
      expect(folders.files[folder.id]!.keys, ['worthly-auto-2026-12-13.json']);
      expect(state.settings.backupStatus!.at, DateTime(2026, 12, 14, 10));
      expect(state.settings.backupStatus!.ok, isTrue);

      // A backup gone from the folder is made again.
      folders.files[folder.id]!.clear();
      final again = autoState(data: state.data, folders: folders);
      await again.init();
      await again.backupsIdle;
      expect(folders.files[folder.id]!.keys, ['worthly-auto-2026-12-14.json']);
    });

    test('a restore keeps this device\'s backup settings', () async {
      final folders = MemoryBackupFolders();
      final state = autoState(data: sample(), folders: folders);
      await state.init();
      await state.setAutoBackup(true, folder: folder);
      final old = AppData(
        settings: const Settings(
          homeCurrency: 'EUR',
          backupFolder: BackupFolder(id: '/elsewhere', name: 'Elsewhere'),
        ),
        entries: sample().entries.take(1).toList(),
      );
      await state.restore(old);
      expect(state.home, 'EUR');
      expect(state.settings.autoBackup, isTrue);
      expect(state.settings.backupFolder, folder);
      await state.backupsIdle;
      final back = await decodeBackup(
        folders.files[folder.id]!['worthly-auto-2026-12-14.json']!,
      );
      expect(back.entries, hasLength(1));
    });

    test('never backs up data it could not load', () async {
      final folders = MemoryBackupFolders();
      final state = AppState(
        storage: _BrokenStorage(),
        rates: RateSource(client: fakeRates()),
        device: FakeDevice(),
        backups: AutoBackups(folders: folders, keys: MemoryBackupKeyStore()),
        autoBackupDelay: Duration.zero,
      );
      await state.init();
      expect(await state.setAutoBackup(true, folder: folder), isNull);
      expect(folders.files, isEmpty);
    });

    test('without automatic backups nothing changes', () async {
      final state = makeState(data: sample());
      await state.init();
      expect(state.autoBackupOn, isFalse);
      expect(await state.setAutoBackup(true, folder: folder), isNull);
      expect(await state.backUpNow(), isNull);
      expect(state.autoBackupProblem, isNull);
    });
  });

  group('on disk', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('worthly-auto-'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('folders: write, read, list and delete', () async {
      final f = DirectoryBackupFolders();
      final where = BackupFolder(id: dir.path, name: 'x');
      await f.write(where, 'a.json', Uint8List.fromList([1, 2]));
      await f.write(where, 'a.json', Uint8List.fromList([3]));
      expect(await f.read(where, 'a.json'), [3]);
      expect(await f.read(where, 'b.json'), isNull);
      expect(await f.list(where), ['a.json']);
      await f.delete(where, 'a.json');
      expect(await f.list(where), isEmpty);
    });

    test('a folder that is gone says so', () async {
      final f = DirectoryBackupFolders();
      final gone = BackupFolder(id: '${dir.path}/nope', name: 'nope');
      await expectLater(
        f.write(gone, 'a.json', Uint8List(1)),
        throwsA(
          isA<BackupFolderException>().having((e) => e.gone, 'gone', isTrue),
        ),
      );
    });

    test('automatic backups into a real folder', () async {
      final auto = AutoBackups(
        folders: DirectoryBackupFolders(),
        keys: FileBackupKeyStore(Directory('${dir.path}/app')),
      );
      final where = BackupFolder(id: '${dir.path}/cloud', name: 'cloud');
      Directory(where.id).createSync();
      final status = await auto.run(sample(), where, DateTime(2026, 12, 14));
      expect(status.ok, isTrue);
      expect(
        Directory(where.id).listSync().map((e) => e.uri.pathSegments.last),
        ['worthly-auto-2026-12-14.json'],
      );
    });

    test('the key file is kept, read and deleted', () async {
      final store = FileBackupKeyStore(Directory('${dir.path}/app'));
      expect(await store.load(), isNull);
      final key = await testKey();
      await store.save(key);
      expect((await store.load())!.key, key.key);
      if (!Platform.isWindows) {
        final mode = store.file.statSync().mode & 0x1FF;
        expect(mode, 0x180);
      }
      store.file.writeAsStringSync('nonsense');
      expect(await store.load(), isNull);
      await store.save(null);
      expect(store.file.existsSync(), isFalse);
      await store.save(null);
    });
  });
}

class _VanishingFolders extends MemoryBackupFolders {
  @override
  Future<Uint8List?> read(BackupFolder folder, String name) async => null;
}

class _BrokenStorage extends MemoryStorage {
  @override
  Future<AppData?> load() async =>
      throw const StorageException('Your saved data could not be read.');
}
