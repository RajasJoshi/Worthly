// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Makes the app's own files readable only by the user who owns them, on
/// Linux and macOS, where new files are usually readable by every user of
/// the computer. Android and iOS already keep each app's files private, and
/// Windows keeps them in the user's own profile, so nothing changes there.
library;

import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

typedef _ChmodLinux = Int32 Function(Pointer<Utf8> path, Uint32 mode);
// mode_t is 16 bits on macOS.
typedef _ChmodMac = Int32 Function(Pointer<Utf8> path, Uint16 mode);
typedef _Chmod = int Function(Pointer<Utf8> path, int mode);

/// rwx------ and rw-------.
const _folderMode = 0x1C0; // 0700
const _fileMode = 0x180; // 0600

final _Chmod? _chmod = _lookUpChmod();

_Chmod? _lookUpChmod() {
  try {
    final libc = DynamicLibrary.process();
    if (Platform.isLinux) {
      return libc.lookupFunction<_ChmodLinux, _Chmod>('chmod');
    }
    if (Platform.isMacOS) {
      return libc.lookupFunction<_ChmodMac, _Chmod>('chmod');
    }
  } on Object catch (_) {
    // No chmod to call: leave the files as the system made them.
  }
  return null;
}

/// Whether [restrictToOwner] can change anything on this platform.
bool get ownerOnlySupported => _chmod != null;

/// Makes [path] owner-only: rwx------ for a [folder], rw------- for a file.
/// Returns whether that worked. Never throws: a file that stays readable is
/// no worse than before, and must not stop a save.
bool restrictToOwner(String path, {bool folder = false}) {
  final chmod = _chmod;
  if (chmod == null) return false;
  final native = path.toNativeUtf8();
  try {
    return chmod(native, folder ? _folderMode : _fileMode) == 0;
  } on Object catch (_) {
    return false;
  } finally {
    malloc.free(native);
  }
}
