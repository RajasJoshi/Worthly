// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// How each platform reaches a folder the user picked for automatic
/// backups.
///
/// - Linux and Windows: a plain path.
/// - macOS: a path, plus a security-scoped bookmark, because the App
///   Sandbox lets Worthly into a picked folder only until it quits. The
///   bookmark opens it again on the next start.
/// - Android: a folder link from the system's folder picker, with a
///   permission Android keeps across restarts. Files go through Android's
///   own document calls, as apps may not write to other folders directly.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import 'auto_backup.dart';
import 'model.dart';
import 'owner_only.dart';

/// The folders for this platform, or null where there is no way to pick
/// one.
BackupFolders? systemBackupFolders() {
  if (Platform.isAndroid) return AndroidBackupFolders();
  if (Platform.isMacOS) return DirectoryBackupFolders(bookmarks: true);
  if (Platform.isLinux || Platform.isWindows) return DirectoryBackupFolders();
  return null;
}

class DirectoryBackupFolders extends BackupFolders {
  DirectoryBackupFolders({this.bookmarks = false});

  /// macOS only: keep and use security-scoped bookmarks.
  final bool bookmarks;

  static const _channel = MethodChannel('io.github.rajasjoshi.worthly/folders');

  /// Paths of folders opened through their bookmark in this run of the
  /// app. A bookmark finds a folder that was moved or renamed.
  final _opened = <String, String>{};

  @override
  Future<BackupFolder?> pick() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Pick a folder for automatic backups',
    );
    if (uri == null) return null;
    final path = uri.toFilePath();
    if (path.isEmpty) return null;
    String? access;
    if (bookmarks) {
      access = await _channel.invokeMethod<String>('bookmark', path);
      if (access == null) {
        throw const BackupFolderException(
          "Worthly couldn't keep access to that folder. Try another one.",
        );
      }
      _opened[path] = path;
    }
    return BackupFolder(id: path, name: _lastPart(path), access: access);
  }

  /// The folder's path, ready to use.
  Future<String> _open(BackupFolder folder) async {
    if (!bookmarks) return folder.id;
    final known = _opened[folder.id];
    if (known != null) return known;
    final access = folder.access;
    if (access == null) {
      throw BackupFolderException(
        "Worthly can't open ${folder.name} any more. Pick the folder again.",
        gone: true,
      );
    }
    String? path;
    try {
      path = await _channel.invokeMethod<String>('open', access);
    } on PlatformException catch (_) {
      path = null;
    }
    if (path == null) {
      throw BackupFolderException(
        "Worthly can't open ${folder.name} any more. Pick the folder again.",
        gone: true,
      );
    }
    _opened[folder.id] = path;
    return path;
  }

  Future<Directory> _dir(BackupFolder folder) async {
    final dir = Directory(await _open(folder));
    if (!await dir.exists()) {
      throw BackupFolderException(
        "The folder ${folder.name} isn't there any more. Connect the drive "
        'it was on, or pick another folder.',
        gone: true,
      );
    }
    return dir;
  }

  @override
  Future<void> write(BackupFolder folder, String name, Uint8List bytes) async {
    final dir = await _dir(folder);
    // A new file swapped in, so a crash never leaves half a backup. The
    // name starts with a dot so sync apps that skip hidden files leave it.
    final tmp = File('${dir.path}/.$name.tmp');
    await tmp.create();
    restrictToOwner(tmp.path);
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${dir.path}/$name');
  }

  @override
  Future<Uint8List?> read(BackupFolder folder, String name) async {
    final f = File('${(await _dir(folder)).path}/$name');
    if (!await f.exists()) return null;
    return f.readAsBytes();
  }

  @override
  Future<List<String>> list(BackupFolder folder) async {
    final dir = await _dir(folder);
    return [
      await for (final e in dir.list(followLinks: false))
        if (e is File) e.uri.pathSegments.last,
    ];
  }

  @override
  Future<void> delete(BackupFolder folder, String name) async {
    final f = File('${(await _dir(folder)).path}/$name');
    if (await f.exists()) await f.delete();
  }

  static String _lastPart(String path) {
    final parts = path
        .split(RegExp(r'[\\/]'))
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.isEmpty ? path : parts.last;
  }
}

/// Talks to BackupFolders.kt.
class AndroidBackupFolders extends BackupFolders {
  static const _channel = MethodChannel('io.github.rajasjoshi.worthly/backups');

  @override
  Future<BackupFolder?> pick() async {
    final m = await _call<Map<Object?, Object?>>('pick');
    if (m == null) return null;
    final id = m['uri'], name = m['name'];
    if (id is! String) return null;
    return BackupFolder(id: id, name: name is String ? name : 'Backups');
  }

  @override
  Future<void> write(BackupFolder folder, String name, Uint8List bytes) =>
      _call<void>('write', {'uri': folder.id, 'name': name, 'bytes': bytes});

  @override
  Future<Uint8List?> read(BackupFolder folder, String name) =>
      _call<Uint8List>('read', {'uri': folder.id, 'name': name});

  @override
  Future<List<String>> list(BackupFolder folder) async {
    final names = await _call<List<Object?>>('list', {'uri': folder.id});
    return [...?names?.whereType<String>()];
  }

  @override
  Future<void> delete(BackupFolder folder, String name) =>
      _call<void>('delete', {'uri': folder.id, 'name': name});

  @override
  Future<void> release(BackupFolder folder) async {
    try {
      await _channel.invokeMethod<void>('release', {'uri': folder.id});
    } on PlatformException catch (_) {}
  }

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      if (e.code == 'gone') {
        throw const BackupFolderException(
          "Worthly can't open the backup folder any more. Pick it again.",
          gone: true,
        );
      }
      throw BackupFolderException(
        e.message ?? "The backup folder couldn't be used.",
      );
    }
  }
}
