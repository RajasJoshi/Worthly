// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/growth.dart';
import 'package:worthly/src/model.dart';

import 'fuzz.dart';

const _codes = ['USD', 'EUR', 'INR', 'GBP'];

/// Entries in a few currencies, oldest first, some missing a rate.
List<Entry> _randomEntries(Random r) {
  final days = <int>{for (var i = 0; i < r.nextInt(8); i++) r.nextInt(2000)};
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
    'growth: the types add up to the change in net worth',
    generate: _randomEntries,
    encode: (e) => utf8.encode(jsonEncode([for (final x in e) x.toJson()])),
    check: (entries) {
      final view = _codes[entries.length % _codes.length];
      final g = growthByType(entries, view);
      final charted = chartSeries(entries, view);
      if (charted.length < 2) {
        if (g != null) throw StateError('Growth from under two entries');
        return;
      }
      if (g == null) throw StateError('No growth from ${charted.length}');
      final scale = charted.fold(1.0, (a, p) => max(a, p.net.abs())) * 1e-9;
      void near(double a, double b, String what) {
        if (!a.isFinite || !b.isFinite || (a - b).abs() > scale * 1e3) {
          throw StateError('$what: $a, expected $b');
        }
      }

      near(g.net.total, charted.last.net - charted.first.net, 'net change');
      near(
        g.all.fold(0.0, (a, t) => a + t.change),
        g.net.total,
        'sum of types',
      );
      for (final t in g.all) {
        if (t.series.length != charted.length) {
          throw StateError('${t.type} has ${t.series.length} points');
        }
        if (t.series.any((p) => p.net < 0)) {
          throw StateError('${t.type} went below zero');
        }
        near(
          t.change,
          t.owed ? t.start - t.end : t.end - t.start,
          '${t.type} change',
        );
      }
    },
  );
}
