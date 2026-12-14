// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:worthly/src/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('app data survives a JSON round trip', () {
    final data = AppData(
      settings: const Settings(homeCurrency: 'INR', lockApp: true),
      entries: [
        entry(DateTime(2026, 2, 1), const [
          Item(name: 'Loan', currency: 'USD', value: 5, owed: true),
        ]),
        entry(DateTime(2026, 1, 1), const [
          Item(name: 'Cash', currency: 'EUR', value: 10),
        ]),
      ],
      changedAt: DateTime.utc(2026, 2, 1, 12),
    );
    final back = AppData.fromJson(
      jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
    );
    expect(back.settings.homeCurrency, 'INR');
    expect(back.settings.lockApp, isTrue);
    expect(back.entries.map((e) => e.date), [
      DateTime(2026, 1, 1),
      DateTime(2026, 2, 1),
    ]);
    expect(back.entries.last.items.single.owed, isTrue);
    expect(back.entries.first.rates.unit('EUR'), 1.08);
    expect(
      back.changedAt!.isAtSameMomentAs(DateTime.utc(2026, 2, 1, 12)),
      isTrue,
    );
  });

  test('rejects files from a newer version', () {
    expect(
      () => AppData.fromJson({'format': 'worthly', 'version': 99}),
      throwsFormatException,
    );
  });

  test('rates convert both ways through the base', () {
    final r = usdBase();
    expect(r.convert(100, 'EUR', 'INR'), closeTo(100 * 1.08 * 92, 1e-6));
    expect(r.convert(92, 'INR', 'USD'), closeTo(1, 1e-12));
    expect(r.convert(1, 'JPY', 'USD'), isNull);
    expect(r.withValue('JPY', 0.0065).manual, isTrue);
  });

  test('needsBackup follows changes and backups', () {
    final d = AppData(changedAt: DateTime(2026, 1, 2));
    expect(d.needsBackup, isTrue);
    final backed = d.copyWith(
      settings: d.settings.copyWith(lastBackupAt: DateTime(2026, 1, 3)),
    );
    expect(backed.needsBackup, isFalse);
  });
}
