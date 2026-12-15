// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Things that need the operating system: file dialogs and unlocking with
/// the device's own password or fingerprint. Kept behind an interface so
/// tests can replace them.
library;

import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:local_auth/local_auth.dart';

class PickedFile {
  const PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

abstract class Device {
  Future<PickedFile?> pickFile(List<String> extensions);

  /// Asks where to save, then writes. False if the user cancelled.
  Future<bool> saveFile(String name, Uint8List bytes, {String mime});

  /// Whether this platform can lock the app behind the device password.
  bool get canLock;

  Future<bool> unlock(String reason);
}

class SystemDevice implements Device {
  /// [auth] and [canLock] are for tests; the app uses the defaults.
  SystemDevice({LocalAuthentication? auth, bool? canLock})
    : _auth = auth ?? LocalAuthentication(),
      _lockOverride = canLock;

  final LocalAuthentication _auth;
  final bool? _lockOverride;

  @override
  Future<PickedFile?> pickFile(List<String> extensions) async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: extensions,
    );
    if (f == null) return null;
    return PickedFile(f.name, await f.readAsBytes());
  }

  @override
  Future<bool> saveFile(
    String name,
    Uint8List bytes, {
    String mime = 'application/octet-stream',
  }) async {
    final uri = await FilePicker.saveFile(
      fileName: name,
      bytes: bytes,
      mimeType: mime,
      dialogTitle: 'Save $name',
    );
    return uri != null;
  }

  @override
  bool get canLock =>
      _lockOverride ??
      Platform.isAndroid ||
          Platform.isMacOS ||
          Platform.isWindows ||
          Platform.isIOS;

  @override
  Future<bool> unlock(String reason) async {
    if (!canLock) return true;
    try {
      if (!await _auth.isDeviceSupported()) return true;
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
