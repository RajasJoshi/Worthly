// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/csv.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/model.dart';

import 'fuzz.dart';

/// Writes [rows] as RFC 4180 CSV with [sep]. Cells holding any of the
/// three separators are quoted too, as spreadsheet apps do, so a one-column
/// file is not mistaken for a tab- or semicolon-separated one.
String writeCsv(List<List<String>> rows, String sep) {
  String cell(String s) =>
      s.contains(RegExp('["\r\n,;\t]')) || s.isEmpty && rows.length > 1
      ? '"${s.replaceAll('"', '""')}"'
      : s;
  return rows.map((r) => r.map(cell).join(sep)).join('\r\n');
}

List<List<String>> randomTable(Random r) {
  final width = 1 + r.nextInt(5);
  return [
    for (var i = 0; i < 1 + r.nextInt(6); i++)
      [
        for (var j = 0; j < width; j++)
          randomText(r, maxLength: 12).replaceAll('\u{FEFF}', ''),
      ],
  ];
}

void main() {
  fuzz<String>(
    'parseCsv never throws on any text',
    generate: (r) => randomText(r, maxLength: 200),
    encode: utf8.encode,
    check: parseCsv,
  );

  fuzz<(List<List<String>>, String)>(
    'CSV written with any separator reads back the same cells',
    generate: (r) => (randomTable(r), [',', ';', '\t'][r.nextInt(3)]),
    encode: (t) => utf8.encode(writeCsv(t.$1, t.$2)),
    check: (t) {
      final (rows, sep) = t;
      final want = [
        for (final row in rows)
          if (row.any((c) => c.trim().isNotEmpty)) row,
      ];
      final got = parseCsv(writeCsv(rows, sep));
      if (jsonEncode(got) != jsonEncode(want)) {
        throw StateError('Wrote ${jsonEncode(want)}\nread ${jsonEncode(got)}');
      }
    },
  );

  fuzz<List<int>>(
    'importing any CSV bytes checks rows without throwing',
    generate: (r) {
      final seed = utf8.encode(
        'Date,Item,Currency,Value,Owed\r\n'
        '2026-12-01,Savings,USD,"1,500.50",no\r\n'
        '01/12/2026,Car loan,EUR,(8000),yes\r\n'
        '1 Dec 2026,Fonds,EUR,"12,5",\r\n',
      );
      return Mutator(r).mutate(seed, maxSteps: 8);
    },
    encode: (b) => b,
    check: (bytes) {
      final table = readTable('fuzz.csv', bytes);
      final m = guessMapping(
        table.headers,
        homeCurrency: 'USD',
        today: DateTime(2026, 12, 14),
      );
      final check = checkImport(table, m);
      for (final row in check.rows) {
        final v = row.item.value;
        if (!v.isFinite || v < 0) throw StateError('bad value $v');
        if (row.item.name.trim().isEmpty) throw StateError('empty name');
      }
      // Everything that passes the check must also survive saving.
      jsonEncode([for (final e in entriesFromImport(check, 'USD')) e.toJson()]);
      expect(check.rows.length, lessThanOrEqualTo(check.total));
      expect(entriesFromImport(check, 'USD'), isA<List<Entry>>());
    },
  );
}
