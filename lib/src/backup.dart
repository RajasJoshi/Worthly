// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Backup files: the app's data as JSON, optionally encrypted with a
/// password (PBKDF2-HMAC-SHA512 to derive a key, then AES-256-GCM).
///
/// The app only writes the file. Uploading it to a cloud drive, such as
/// Proton Drive, is left to the user.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'model.dart';

class BackupException implements Exception {
  const BackupException(this.message, {this.wrongPassword = false});
  final String message;
  final bool wrongPassword;
  @override
  String toString() => message;
}

const encryptedFormat = 'worthly-encrypted';
const defaultIterations = 210000;

/// The most key-derivation rounds a backup may ask for. The file says how
/// many to use, and the rounds run before the password can be checked, so
/// this limit is the most work a damaged or crafted file can cause. Ten
/// times the default leaves room to raise the default later; Worthly has
/// only ever written [defaultIterations].
const maxIterations = 10 * defaultIterations;

/// File name for a backup made on [now], such as
/// `worthly-backup-2026-12-01.json`.
String backupFileName(DateTime now, {bool encrypted = false}) =>
    'worthly-backup-${formatIsoDate(now)}${encrypted ? '.locked' : ''}.json';

Uint8List encodePlain(AppData data) => Uint8List.fromList(
  utf8.encode(const JsonEncoder.withIndent('  ').convert(data.toJson())),
);

Future<Uint8List> encodeEncrypted(
  AppData data,
  String password, {
  int iterations = defaultIterations,
  Random? random,
}) async {
  // Restore refuses any other count, so never write one.
  RangeError.checkValueInInterval(iterations, 1, maxIterations, 'iterations');
  final rnd = random ?? Random.secure();
  final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
  final nonce = List<int>.generate(12, (_) => rnd.nextInt(256));
  final key = await _deriveKey(password, salt, iterations);
  final box = await AesGcm.with256bits().encrypt(
    utf8.encode(jsonEncode(data.toJson())),
    secretKey: SecretKey(key),
    nonce: nonce,
  );
  final wrapper = {
    'format': encryptedFormat,
    'version': 1,
    'kdf': 'pbkdf2-hmac-sha512',
    'iterations': iterations,
    'salt': base64Encode(salt),
    'cipher': 'aes-256-gcm',
    'nonce': base64Encode(nonce),
    'data': base64Encode(box.cipherText),
    'mac': base64Encode(box.mac.bytes),
  };
  return Uint8List.fromList(
    utf8.encode(const JsonEncoder.withIndent('  ').convert(wrapper)),
  );
}

/// True if [bytes] is a password-protected backup.
bool isEncrypted(List<int> bytes) {
  final m = _readJson(bytes);
  return m['format'] == encryptedFormat;
}

/// Reads a backup. [password] is needed if the file is encrypted.
Future<AppData> decodeBackup(List<int> bytes, {String? password}) async {
  var json = _readJson(bytes);
  if (json['format'] == encryptedFormat) {
    if (password == null || password.isEmpty) {
      throw const BackupException(
        'This backup needs its password.',
        wrongPassword: true,
      );
    }
    json = await _decrypt(json, password);
  }
  if (json['format'] != 'worthly') {
    throw const BackupException('This is not an Worthly backup.');
  }
  try {
    return AppData.fromJson(json);
  } on FormatException catch (e) {
    throw BackupException(e.message);
  } catch (_) {
    throw const BackupException('This backup could not be read.');
  }
}

Map<String, dynamic> _readJson(List<int> bytes) {
  try {
    final v = jsonDecode(utf8.decode(bytes));
    if (v is Map<String, dynamic>) return v;
  } catch (_) {}
  throw const BackupException('This is not an Worthly backup.');
}

Future<Map<String, dynamic>> _decrypt(
  Map<String, dynamic> w,
  String password,
) async {
  final List<int> salt, nonce, data, mac;
  final int iterations;
  try {
    if (w['kdf'] != 'pbkdf2-hmac-sha512' || w['cipher'] != 'aes-256-gcm') {
      throw const FormatException();
    }
    iterations = w['iterations'] as int;
    if (iterations < 1 || iterations > maxIterations) {
      throw const FormatException();
    }
    salt = base64Decode(w['salt'] as String);
    nonce = base64Decode(w['nonce'] as String);
    data = base64Decode(w['data'] as String);
    mac = base64Decode(w['mac'] as String);
  } catch (_) {
    throw const BackupException('This backup could not be read.');
  }
  final key = await _deriveKey(password, salt, iterations);
  final List<int> clear;
  try {
    clear = await AesGcm.with256bits().decrypt(
      SecretBox(data, nonce: nonce, mac: Mac(mac)),
      secretKey: SecretKey(key),
    );
  } on SecretBoxAuthenticationError {
    throw const BackupException(
      'That password is not right.',
      wrongPassword: true,
    );
  }
  final v = jsonDecode(utf8.decode(clear));
  if (v is! Map<String, dynamic>) {
    throw const BackupException('This backup could not be read.');
  }
  return v;
}

/// Key derivation is slow on purpose, so it runs off the main thread.
Future<List<int>> _deriveKey(String password, List<int> salt, int iterations) {
  Future<List<int>> derive() async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha512(),
      iterations: iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);
    return key.extractBytes();
  }

  return Isolate.run(derive);
}

/// What restoring a backup would change, for the "Replace your data?"
/// preview.
class RestorePreview {
  RestorePreview(this.backup, this.current);

  final AppData backup;
  final AppData current;

  int get backupEntries => backup.entries.length;
  int get currentEntries => current.entries.length;
  DateTime? get backupMadeOn =>
      backup.settings.lastBackupAt ?? backup.changedAt;
  DateTime? get latestInBackup =>
      backup.entries.isEmpty ? null : backup.entries.last.date;

  /// Dates of entries here that the backup does not have.
  List<DateTime> get willBeLost {
    final inBackup = {for (final e in backup.entries) e.date};
    return [
      for (final e in current.entries)
        if (!inBackup.contains(e.date)) e.date,
    ];
  }
}
