// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Keeps the app's data in one JSON file in the app's own folder on the
/// device. Nothing is sent anywhere. On Linux and macOS the folder and its
/// files are readable only by the user who owns them.
library;

import 'dart:convert';
import 'dart:io';

import 'model.dart';
import 'owner_only.dart';

class StorageException implements Exception {
  const StorageException(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class Storage {
  /// The saved data, or null on first run.
  Future<AppData?> load();
  Future<void> save(AppData data);

  /// Saves a copy before a restore replaces the data. Returns where.
  Future<String> saveCopy(AppData data, String label);
}

class FileStorage implements Storage {
  FileStorage(this.directory);

  final Directory directory;

  File get file => File('${directory.path}/worthly.json');

  /// How many copies of each label [saveCopy] keeps. Older ones are
  /// deleted, newest kept.
  static const keptCopies = 5;

  @override
  Future<AppData?> load() async {
    final f = file;
    if (!await f.exists()) return null;
    // Files from earlier versions may be readable by every user.
    restrictToOwner(directory.path, folder: true);
    restrictToOwner(f.path);
    try {
      final json = jsonDecode(await f.readAsString());
      return AppData.fromJson(json as Map<String, dynamic>);
    } on FormatException catch (e) {
      throw StorageException('Your saved data could not be read: ${e.message}');
    } catch (_) {
      throw const StorageException('Your saved data could not be read.');
    }
  }

  /// Saves run one at a time, in the order they were asked for. Two at
  /// once would share the temporary file, and one of them would fail.
  Future<void> _saving = Future.value();

  @override
  Future<void> save(AppData data) {
    final next = _saving.then((_) => _write(data));
    // A failed save is reported to its caller, and later saves still run.
    _saving = next.catchError((Object _) {});
    return next;
  }

  Future<void> _write(AppData data) async {
    await _prepareFolder();
    // Write a new file and swap it in, so a crash never leaves half a file.
    // The swapped-in file keeps the temporary file's owner-only mode.
    final tmp = File('${file.path}.tmp');
    await _writePrivate(tmp, data);
    await tmp.rename(file.path);
  }

  @override
  Future<String> saveCopy(AppData data, String label) async {
    await _prepareFolder();
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final f = File('${directory.path}/$label-$stamp.json');
    await _writePrivate(f, data);
    await _pruneCopies(label);
    return f.path;
  }

  Future<void> _prepareFolder() async {
    await directory.create(recursive: true);
    restrictToOwner(directory.path, folder: true);
  }

  /// Makes [f] owner-only before any data goes into it, then writes.
  Future<void> _writePrivate(File f, AppData data) async {
    await f.create();
    restrictToOwner(f.path);
    await f.writeAsString(jsonEncode(data.toJson()), flush: true);
  }

  /// Deletes all but the newest [keptCopies] copies made with [label]. Only
  /// files named the way [saveCopy] names them are touched.
  Future<void> _pruneCopies(String label) async {
    final name = RegExp(
      '^${RegExp.escape(label)}-'
      r'\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}\.json$',
    );
    final copies = <File>[];
    await for (final e in directory.list(followLinks: false)) {
      if (e is File && name.hasMatch(e.uri.pathSegments.last)) copies.add(e);
    }
    if (copies.length <= keptCopies) return;
    // The time in the name sorts oldest first.
    copies.sort((a, b) => a.path.compareTo(b.path));
    for (final old in copies.take(copies.length - keptCopies)) {
      try {
        await old.delete();
      } on FileSystemException catch (_) {
        // A copy that can't be deleted now is tried again next time.
      }
    }
  }
}

/// Keeps data in memory only. Used by tests.
class MemoryStorage implements Storage {
  MemoryStorage([this.data]);
  AppData? data;
  final copies = <String, AppData>{};
  int saves = 0;

  @override
  Future<AppData?> load() async => data;

  @override
  Future<void> save(AppData data) async {
    saves++;
    this.data = data;
  }

  @override
  Future<String> saveCopy(AppData data, String label) async {
    copies[label] = data;
    return label;
  }
}
