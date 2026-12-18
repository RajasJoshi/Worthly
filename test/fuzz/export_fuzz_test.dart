// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/csv.dart';
import 'package:worthly/src/currencies.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/xlsx.dart';

import 'fuzz.dart';
import 'model_fuzz_test.dart' show randomAdded, randomItem;

/// Names as people type them: any text, but not empty or padded with
/// spaces, which import trims, and not made only of control characters,
/// which an .xlsx file can't hold.
String _name(Random r) {
  while (true) {
    final s = randomText(r, maxLength: 24).trim();
    if (s.replaceAll(_control, '').trim().isNotEmpty) return s;
  }
}

AppData _data(Random r) {
  String code() => currencies[r.nextInt(currencies.length)].code;
  final days = <int>{
    for (var i = 0; i < 1 + r.nextInt(4); i++) r.nextInt(60000),
  };
  return AppData(
    settings: Settings(homeCurrency: code()),
    entries: [
      for (final d in days)
        Entry(
          id: 'e$d',
          // 1880 to 2044, so both date serials and dates written as text
          // are covered.
          date: DateTime(1880).add(Duration(days: d)),
          rates: Rates(base: code(), values: const {}),
          items: [
            for (var i = 0; i < 1 + r.nextInt(4); i++)
              randomItem(r, name: _name(r), currency: code()),
          ],
          added: randomAdded(r, code()),
        ),
    ],
  );
}

/// What an exported file must import back as: every item, in order, with
/// its date.
/// [xmlSafe] drops the characters an .xlsx file can't hold (XML 1.0 has no
/// way to write control characters), as the Excel export does.
void _roundTrip(
  String fileName,
  List<int> bytes,
  AppData data, {
  bool xmlSafe = false,
}) {
  final t = readTable(fileName, bytes);
  final m = guessMapping(
    t.headers,
    homeCurrency: data.settings.homeCurrency ?? 'USD',
    today: DateTime(2026, 12, 14),
  );
  final check = checkImport(t, m);
  final rows = check.rows;
  final added = [for (final e in entriesFromImport(check, 'USD')) e.added];
  final wantAdded = [for (final e in data.entries) e.added];
  if (added.length != wantAdded.length ||
      [for (var k = 0; k < added.length; k++) added[k] == wantAdded[k]]
          .contains(false)) {
    throw StateError('Wrote money added $wantAdded, read back $added');
  }
  final want = [
    for (final e in data.entries)
      for (final i in e.items)
        (
          dateOnly(e.date),
          xmlSafe ? _withName(i, i.name.replaceAll(_control, '').trim()) : i,
        ),
  ];
  final got = [for (final r in rows) (r.date, r.item)];
  if (got.length != want.length) {
    throw StateError('Wrote ${want.length} rows, read ${got.length}');
  }
  for (var k = 0; k < want.length; k++) {
    final (wd, wi) = want[k];
    final (gd, gi) = got[k];
    if (gd != wd || gi != wi) {
      throw StateError(
        'Row $k: wrote $wd ${jsonEncode(wi.toJson())}\n'
        'read back $gd ${jsonEncode(gi.toJson())}',
      );
    }
  }
}

final _control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

Item _withName(Item i, String name) => Item(
  name: name,
  currency: i.currency,
  value: i.value,
  type: i.type,
  kind: i.kind,
);

void main() {
  fuzz<AppData>(
    'export: CSV imports back as written',
    generate: _data,
    encode: (d) => utf8.encode(jsonEncode(d.toJson())),
    check: (d) => _roundTrip('export.csv', csvBytes(d), d),
  );

  fuzz<AppData>(
    'export: Excel imports back as written',
    generate: _data,
    encode: (d) => utf8.encode(jsonEncode(d.toJson())),
    check: (d) => _roundTrip('export.xlsx', xlsxBytes(d), d, xmlSafe: true),
  );
}
