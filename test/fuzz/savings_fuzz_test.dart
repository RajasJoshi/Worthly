// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/savings.dart';

import 'fuzz.dart';

const _codes = ['USD', 'EUR', 'INR', 'GBP'];

/// Entries in a few currencies, oldest first, some missing a rate and some
/// with money added.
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
        added: r.nextInt(3) == 0
            ? null
            : MoneyAdded(
                (r.nextInt(200000) - 50000).toDouble(),
                _codes[r.nextInt(_codes.length)],
              ),
      ),
  ];
}

void main() {
  fuzz<List<Entry>>(
    'savings: money added and growth add up to the change',
    generate: _randomEntries,
    encode: (e) => utf8.encode(jsonEncode([for (final x in e) x.toJson()])),
    check: (entries) {
      final view = _codes[entries.length % _codes.length];
      final s = savingsSummary(entries, view);
      final charted = chartSeries(entries, view);
      if (s == null) return;
      if (s.periods.isEmpty || s.periods.length > s.changes) {
        throw StateError('${s.periods.length} of ${s.changes} periods');
      }
      if (s.changes != charted.length - 1) {
        throw StateError('${s.changes} changes from ${charted.length}');
      }
      final scale = charted.fold(1.0, (a, p) => max(a, p.net.abs())) * 1e-9;
      for (final p in s.periods) {
        final a = charted.firstWhere((c) => c.date == p.from);
        final b = charted.firstWhere((c) => c.date == p.to);
        if ((p.change - (b.net - a.net)).abs() > scale * 1e3 ||
            !p.added.isFinite ||
            (p.growth + p.added - p.change).abs() > scale * 1e3) {
          throw StateError('Period ${p.from} to ${p.to} does not add up');
        }
        if (!p.to.isAfter(p.from)) throw StateError('Empty period');
      }
      final pc = s.percent;
      if (pc != null && !pc.isFinite) throw StateError('Percent $pc');
      final pm = s.perMonth;
      if (pm != null && !pm.isFinite) throw StateError('Per month $pm');
    },
  );
}
