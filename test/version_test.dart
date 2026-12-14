// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:worthly/src/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(
      r'^version:\s*([0-9.]+)\+',
      multiLine: true,
    ).firstMatch(pubspec)!;
    expect(
      appVersion,
      m[1],
      reason: 'Update appVersion in lib/src/config.dart',
    );
  });

  test('the changelog has an entry for this version', () {
    expect(File('CHANGELOG.md').readAsStringSync(), contains('## $appVersion'));
  });
}
