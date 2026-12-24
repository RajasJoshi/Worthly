// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Automatic backups: after a change, a backup file goes to a folder the
/// user picked, such as one their cloud drive's app keeps in sync. Each
/// file is read back and opened the way a restore would before it counts.
///
/// One file is kept for each day with changes, named like
/// `worthly-auto-2026-12-24.json`, and the newest [AutoBackups.kept] stay.
/// Worthly only ever deletes files with that kind of name.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'backup.dart';
import 'model.dart';
import 'owner_only.dart';

class BackupFolderException implements Exception {
  const BackupFolderException(this.message, {this.gone = false});
  final String message;

  /// True when the folder can't be opened at all any more, as when it was
  /// deleted or the permission to use it was taken back. Picking it again
  /// is the fix.
  final bool gone;
  @override
  String toString() => message;
}

/// Reading and writing files in folders the user picked. Each platform
/// reaches those folders its own way.
abstract class BackupFolders {
  /// Asks the user for a folder. Null if they cancelled.
  Future<BackupFolder?> pick();

  /// Writes [bytes] to the file [name] in [folder], replacing it.
  Future<void> write(BackupFolder folder, String name, Uint8List bytes);

  /// The file [name] in [folder], or null if there is none.
  Future<Uint8List?> read(BackupFolder folder, String name);

  /// The names of the files in [folder].
  Future<List<String>> list(BackupFolder folder);

  Future<void> delete(BackupFolder folder, String name);

  /// Called when Worthly stops using [folder], so a permission to use it
  /// can be given back.
  Future<void> release(BackupFolder folder) async {}
}

/// Keeps the key that locks automatic backups, so the password isn't
/// asked for each time. It stays on this device, in Worthly's own folder,
/// and never goes into a backup.
abstract class BackupKeyStore {
  Future<BackupKey?> load();

  /// Saves [key], or deletes the saved one when null.
  Future<void> save(BackupKey? key);
}

class FileBackupKeyStore implements BackupKeyStore {
  FileBackupKeyStore(this.directory);
  final Directory directory;

  File get file => File('${directory.path}/backup-key.json');

  @override
  Future<BackupKey?> load() async {
    try {
      final f = file;
      if (!await f.exists()) return null;
      restrictToOwner(f.path);
      return BackupKey.fromJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(BackupKey? key) async {
    final f = file;
    if (key == null) {
      if (await f.exists()) await f.delete();
      return;
    }
    await directory.create(recursive: true);
    restrictToOwner(directory.path, folder: true);
    final tmp = File('${f.path}.tmp');
    await tmp.create();
    restrictToOwner(tmp.path);
    await tmp.writeAsString(jsonEncode(key.toJson()), flush: true);
    await tmp.rename(f.path);
  }
}

class MemoryBackupKeyStore implements BackupKeyStore {
  MemoryBackupKeyStore([this.key]);
  BackupKey? key;

  @override
  Future<BackupKey?> load() async => key;

  @override
  Future<void> save(BackupKey? key) async => this.key = key;
}

final _autoName = RegExp(
  r'^worthly-auto-(\d{4}-\d{2}-\d{2})(\.locked)?\.json$',
);

/// The name of the automatic backup for [day].
String autoBackupName(DateTime day, {bool locked = false}) =>
    'worthly-auto-${formatIsoDate(day)}${locked ? '.locked' : ''}.json';

bool isAutoBackupName(String name) => _autoName.hasMatch(name);

class AutoBackups {
  AutoBackups({required this.folders, required this.keys});

  final BackupFolders folders;
  final BackupKeyStore keys;

  /// How many daily files to keep.
  static const kept = 10;

  /// Writes today's backup of [data] to [folder], reads it back and checks
  /// it, then deletes the oldest automatic backups past [kept].
  Future<BackupStatus> run(
    AppData data,
    BackupFolder folder,
    DateTime now,
  ) async {
    final key = await keys.load();
    final name = autoBackupName(now, locked: key != null);
    final Uint8List bytes;
    try {
      bytes = key == null ? encodePlain(data) : await encodeWithKey(data, key);
    } catch (_) {
      return BackupStatus(at: now, problem: 'The backup could not be made.');
    }
    try {
      await folders.write(folder, name, bytes);
    } on BackupFolderException catch (e) {
      return BackupStatus(at: now, problem: e.message);
    } catch (_) {
      return BackupStatus(
        at: now,
        problem:
            "Couldn't write to ${folder.name}. Check that it's there "
            'and has space.',
      );
    }
    final status = await _check(data, folder, name, key, now);
    if (status.ok) await _tidy(folder, name);
    return status;
  }

  /// Reads the newest automatic backup in [folder] back and checks that it
  /// still holds [data], as when Worthly opens with nothing new to back
  /// up. A folder with none counts as a problem.
  Future<BackupStatus> checkLatest(
    AppData data,
    BackupFolder folder,
    DateTime now,
  ) async {
    final List<String> names;
    try {
      names = await folders.list(folder);
    } on BackupFolderException catch (e) {
      return BackupStatus(at: now, problem: e.message);
    } catch (_) {
      return BackupStatus(at: now, problem: "Couldn't open ${folder.name}.");
    }
    final auto = names.where(isAutoBackupName).toList()..sort(_newestFirst);
    if (auto.isEmpty) {
      return BackupStatus(
        at: now,
        problem: 'There is no automatic backup in ${folder.name}.',
      );
    }
    return _check(data, folder, auto.first, await keys.load(), now);
  }

  Future<BackupStatus> _check(
    AppData data,
    BackupFolder folder,
    String name,
    BackupKey? key,
    DateTime now,
  ) async {
    Uint8List? back;
    try {
      back = await folders.read(folder, name);
    } on BackupFolderException catch (e) {
      return BackupStatus(at: now, problem: e.message);
    } catch (_) {
      back = null;
    }
    if (back == null) {
      return BackupStatus(
        at: now,
        problem: "The backup couldn't be read back from ${folder.name}.",
      );
    }
    final problem = await checkBackup(back, data, key: key);
    return BackupStatus(at: now, file: name, problem: problem);
  }

  /// Keeps one file for today (locked or not, as just written) and the
  /// newest [kept] days. Deleting is best effort: a file left now goes
  /// next time.
  Future<void> _tidy(BackupFolder folder, String written) async {
    try {
      final names = (await folders.list(folder)).where(isAutoBackupName);
      final day = _autoName.firstMatch(written)!.group(1);
      final old = <String>[];
      final days = <String>{};
      final sorted = names.toList()..sort(_newestFirst);
      for (final n in sorted) {
        final d = _autoName.firstMatch(n)!.group(1)!;
        if (n == written) {
          days.add(d);
        } else if (d == day || days.contains(d) || days.length >= kept) {
          old.add(n);
        } else {
          days.add(d);
        }
      }
      for (final n in old) {
        await folders.delete(folder, n);
      }
    } catch (_) {}
  }
}

/// Newest day first; for one day, a locked file before a plain one.
int _newestFirst(String a, String b) {
  final da = _autoName.firstMatch(a)!.group(1)!;
  final db = _autoName.firstMatch(b)!.group(1)!;
  final byDay = db.compareTo(da);
  if (byDay != 0) return byDay;
  return b.compareTo(a);
}

/// Folders in memory. Used by tests.
class MemoryBackupFolders extends BackupFolders {
  final files = <String, Map<String, Uint8List>>{};
  BackupFolder? nextPick;

  /// When set, writing throws this.
  Exception? writeError;

  /// When set, reading back gives these bytes instead of the file's.
  Uint8List? readBack;
  final released = <BackupFolder>[];

  @override
  Future<BackupFolder?> pick() async => nextPick;

  @override
  Future<void> write(BackupFolder folder, String name, Uint8List bytes) async {
    if (writeError != null) throw writeError!;
    (files[folder.id] ??= {})[name] = bytes;
  }

  @override
  Future<Uint8List?> read(BackupFolder folder, String name) async =>
      readBack ?? files[folder.id]?[name];

  @override
  Future<List<String>> list(BackupFolder folder) async => [
    ...?files[folder.id]?.keys,
  ];

  @override
  Future<void> delete(BackupFolder folder, String name) async =>
      files[folder.id]?.remove(name);

  @override
  Future<void> release(BackupFolder folder) async => released.add(folder);
}
