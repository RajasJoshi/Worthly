// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Keeps the app's data in one JSON file in the app's own folder on the
/// device. Nothing is sent anywhere.
library;

import 'dart:convert';
import 'dart:io';

import 'model.dart';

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

  @override
  Future<AppData?> load() async {
    final f = file;
    if (!await f.exists()) return null;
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
    await directory.create(recursive: true);
    // Write a new file and swap it in, so a crash never leaves half a file.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data.toJson()), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<String> saveCopy(AppData data, String label) async {
    await directory.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final f = File('${directory.path}/$label-$stamp.json');
    await f.writeAsString(jsonEncode(data.toJson()), flush: true);
    return f.path;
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
