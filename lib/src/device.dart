// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Things that need the operating system: file dialogs and unlocking with
/// the device's own password or fingerprint. Kept behind an interface so
/// tests can replace them.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

class PickedFile {
  const PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// How asking the device to confirm it's the owner went.
enum UnlockResult {
  /// The owner confirmed with a fingerprint, face, PIN or password.
  unlocked,

  /// The prompt was cancelled, failed or refused. Asking again may work.
  failed,

  /// The device has no screen lock (no PIN, pattern or password, or no
  /// Windows Hello), so nothing can confirm it's the owner. Asking again
  /// only works once one is set up.
  noScreenLock,
}

abstract class Device {
  Future<PickedFile?> pickFile(List<String> extensions);

  /// Asks where to save, then writes. False if the user cancelled.
  Future<bool> saveFile(String name, Uint8List bytes, {String mime});

  /// Whether this platform can lock the app behind the device password.
  bool get canLock;

  /// Asks the device to confirm it's the owner. Never answers
  /// [UnlockResult.unlocked] without a prompt the owner passed, except on
  /// platforms where [canLock] is false, which have no lock at all.
  Future<UnlockResult> unlock(String reason);

  /// Asks the system to keep the screen out of places where others could
  /// see it later, such as the recent-apps preview. Only Android 12 and
  /// earlier use this: Android 13 and later always leave the screen out of
  /// the recent apps, and the other platforms have nothing to change.
  void setPrivateScreen(bool on);
}

class SystemDevice implements Device {
  /// [auth] and [canLock] are for tests; the app uses the defaults.
  SystemDevice({LocalAuthentication? auth, bool? canLock, bool? android})
    : _auth = auth ?? LocalAuthentication(),
      _lockOverride = canLock,
      _android = android ?? Platform.isAndroid;

  final LocalAuthentication _auth;
  final bool? _lockOverride;
  final bool _android;

  static const _privacy = MethodChannel('io.github.rajasjoshi.worthly/privacy');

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
  Future<UnlockResult> unlock(String reason) async {
    if (!canLock) return UnlockResult.unlocked;
    try {
      // With no screen lock or Windows Hello there is nothing to ask, so
      // this must not count as unlocked.
      if (!await _auth.isDeviceSupported()) return UnlockResult.noScreenLock;
      final ok = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return ok ? UnlockResult.unlocked : UnlockResult.failed;
    } on LocalAuthException catch (e) {
      return e.code == LocalAuthExceptionCode.noCredentialsSet
          ? UnlockResult.noScreenLock
          : UnlockResult.failed;
    } catch (_) {
      return UnlockResult.failed;
    }
  }

  @override
  void setPrivateScreen(bool on) {
    if (!_android) return;
    // Nothing waits for this, and a failure only means the recent apps may
    // show the screen, as they did before.
    unawaited(
      _privacy.invokeMethod<void>('setPrivate', on).catchError((Object _) {}),
    );
  }
}
