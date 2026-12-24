// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/currencies.dart';
import 'package:worthly/src/model.dart';

import 'fuzz.dart';

/// Random but valid app data.
AppData randomAppData(Random r, {int? entries}) {
  String code() => currencies[r.nextInt(currencies.length)].code;
  final home = code();
  final days = <int>{
    for (var i = 0; i < (entries ?? r.nextInt(6)); i++) r.nextInt(20000),
  };
  return AppData(
    settings: Settings(
      homeCurrency: r.nextBool() ? home : null,
      indianGrouping: r.nextBool(),
      appearance: Appearance.values[r.nextInt(Appearance.values.length)],
      accent: Accent.values[r.nextInt(Accent.values.length)],
      trueBlack: r.nextBool(),
      reminder: ReminderEvery.values[r.nextInt(ReminderEvery.values.length)],
      lockApp: r.nextBool(),
      hideOnOpen: r.nextBool(),
      passwordBackups: r.nextBool(),
      lastBackupAt: r.nextBool()
          ? DateTime.utc(2026, 1, 1).add(Duration(seconds: r.nextInt(1 << 30)))
          : null,
    ),
    changedAt: r.nextBool()
        ? DateTime.utc(2026, 1, 1).add(Duration(seconds: r.nextInt(1 << 30)))
        : null,
    goal: r.nextBool()
        ? Goal(
            amount: randomAmount(r).abs() + 1,
            currency: code(),
            by: r.nextBool()
                ? DateTime(2000).add(Duration(days: r.nextInt(40000)))
                : null,
          )
        : null,
    entries: [
      for (final d in days)
        Entry(
          id: 'e$d',
          date: DateTime(1980).add(Duration(days: d)),
          rates: Rates(
            base: home,
            values: {
              for (var i = 0; i < r.nextInt(4); i++)
                code(): 0.001 + r.nextDouble() * 100,
            },
            manual: r.nextBool(),
          ),
          items: [
            for (var i = 0; i < 1 + r.nextInt(5); i++)
              randomItem(
                r,
                name: randomText(r, maxLength: 20),
                currency: code(),
              ),
          ],
          added: randomAdded(r, code()),
        ),
    ],
  );
}

/// Money added for an entry, or none, chosen at random.
MoneyAdded? randomAdded(Random r, String currency) =>
    r.nextBool() ? MoneyAdded(randomAmount(r), currency) : null;

/// An item with no type, a type, or an account type, chosen at random.
Item randomItem(Random r, {required String name, required String currency}) {
  final value = randomAmount(r).abs();
  return switch (r.nextInt(3)) {
    0 => Item(name: name, currency: currency, value: value, owed: r.nextBool()),
    1 => Item(
      name: name,
      currency: currency,
      value: value,
      type: AssetClass.values[r.nextInt(AssetClass.values.length)],
    ),
    _ => Item.ofKind(
      name: name,
      currency: currency,
      value: value,
      kind: accountKinds[r.nextInt(accountKinds.length)],
    ),
  };
}

void main() {
  fuzz<AppData>(
    'model: data reads back exactly as it was saved',
    generate: randomAppData,
    encode: (d) => utf8.encode(jsonEncode(d.toJson())),
    check: (d) {
      final text = jsonEncode(d.toJson());
      final back = AppData.fromJson(jsonDecode(text) as Map<String, dynamic>);
      final again = jsonEncode(back.toJson());
      if (again != text) throw StateError('Saved $text\nread back $again');
    },
  );
}
