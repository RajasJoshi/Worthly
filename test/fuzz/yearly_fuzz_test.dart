// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/yearly.dart';

import 'fuzz.dart';

const _codes = ['USD', 'EUR', 'INR', 'GBP'];

/// Entries over about five years in a few currencies, oldest first, some
/// missing a rate.
List<Entry> _randomEntries(Random r) {
  final days = <int>{for (var i = 0; i < r.nextInt(12); i++) r.nextInt(2000)};
  return [
    for (final d in days.toList()..sort())
      Entry(
        id: 'e$d',
        date: DateTime(2020).add(Duration(days: d)),
        rates: Rates(
          base: 'USD',
          values: {
            for (final c in _codes.skip(1))
              if (r.nextInt(10) > 0) c: 0.001 + r.nextDouble() * 100,
          },
        ),
        items: [
          for (var i = 0; i < 1 + r.nextInt(5); i++)
            Item(
              name: 'Item $i',
              currency: _codes[r.nextInt(_codes.length)],
              value: r.nextBool() ? r.nextInt(1000000).toDouble() : 0,
              type: AssetClass.values[r.nextInt(AssetClass.values.length)],
            ),
        ],
      ),
  ];
}

void main() {
  fuzz<List<Entry>>(
    'yearly reports: the years add up to the change over all entries',
    generate: _randomEntries,
    encode: (e) => utf8.encode(jsonEncode([for (final x in e) x.toJson()])),
    check: (entries) {
      final view = _codes[entries.length % _codes.length];
      final reports = yearlyReports(entries, view);
      final charted = chartSeries(entries, view);
      if (charted.isEmpty) {
        if (reports.isNotEmpty) throw StateError('Reports with no rates');
        return;
      }
      final years = {for (final p in charted) p.date.year}.toList()..sort();
      final got = [for (final r in reports.reversed) r.year];
      if (got.join(',') != years.join(',')) {
        throw StateError('Years $got, expected $years');
      }
      final counted = reports.fold(0, (a, r) => a + r.entries);
      if (counted != charted.length) {
        throw StateError('$counted entries counted of ${charted.length}');
      }

      final scale = charted.fold(1.0, (a, p) => max(a, p.net.abs())) * 1e-9;
      void near(double a, double b, String what) {
        if (!a.isFinite || !b.isFinite || (a - b).abs() > scale * 1e3) {
          throw StateError('$what: $a, expected $b');
        }
      }

      near(
        reports.fold(0.0, (a, r) => a + r.change.total),
        charted.last.net - charted.first.net,
        'sum of years',
      );
      for (var i = 0; i < reports.length; i++) {
        final r = reports[i];
        near(r.change.total, r.end - r.start, '${r.year} change');
        if (r.to.year != r.year || r.from.isAfter(r.to)) {
          throw StateError('${r.year} runs from ${r.from} to ${r.to}');
        }
        // Each year starts where the one before it ended.
        if (i + 1 < reports.length) {
          final before = reports[i + 1];
          if (r.from != before.to) {
            throw StateError('${r.year} starts at ${r.from}, not ${before.to}');
          }
          near(r.start, before.end, '${r.year} start');
        }
        final g = r.growth;
        if (g != null) {
          near(
            g.all.fold(0.0, (a, t) => a + t.change),
            r.change.total,
            '${r.year} sum of types',
          );
        }
      }
    },
  );
}
