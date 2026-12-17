// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/projection.dart';

import 'fuzz.dart';

typedef _Point = ({DateTime date, double net});

/// Up to 12 entries over up to 5 years, some on the same day, worth from
/// deep in debt to a lot.
List<_Point> _randomSeries(Random r) {
  final span = r.nextBool() ? r.nextInt(200) : r.nextInt(1900);
  final days = [for (var i = 0; i < r.nextInt(13); i++) r.nextInt(span + 1)]
    ..sort();
  final scale = pow(10, r.nextInt(10)).toDouble();
  return [
    for (final d in days)
      (
        date: DateTime(2020, 1, 1 + d, r.nextInt(24)),
        net: (r.nextDouble() * 2 - 0.7) * scale,
      ),
  ];
}

void main() {
  fuzz<List<_Point>>(
    'projection: shown only for enough history, between the slopes it saw',
    generate: _randomSeries,
    encode: (s) => utf8.encode(
      jsonEncode([
        for (final p in s) [p.date.toIso8601String(), p.net],
      ]),
    ),
    check: (series) {
      final p = projectNetWorth(series);
      final span = series.isEmpty
          ? 0
          : daysBetween(series.first.date, series.last.date);
      final enough =
          series.length >= projectionMinEntries && span >= projectionMinDays;
      if (p == null) {
        if (enough) throw StateError('No projection from enough history');
        return;
      }
      if (!enough) throw StateError('A projection from too little history');

      final ahead = daysBetween(p.from, p.to);
      if (p.entries != series.length || p.days != span) {
        throw StateError('Counted ${p.entries} over ${p.days}');
      }
      if (ahead != min(span, projectionMaxDays)) {
        throw StateError('Goes $ahead days ahead after $span');
      }
      if (p.start != series.last.net || p.from != series.last.date) {
        throw StateError('Does not start at the latest entry');
      }
      if (!p.value.isFinite || !p.perDay.isFinite) {
        throw StateError('Not finite: ${p.value}, ${p.perDay}');
      }
      final tolerance = series.fold(1.0, (a, s) => max(a, s.net.abs())) * 1e-9;
      if ((p.value - (p.start + p.perDay * ahead)).abs() > tolerance * 400) {
        throw StateError('Value ${p.value} is off the trend');
      }

      // A best-fit slope is a weighted average of the slopes between pairs
      // of entries, so it lies between the smallest and the largest.
      var lo = double.infinity, hi = double.negativeInfinity;
      for (var i = 0; i < series.length; i++) {
        for (var j = i + 1; j < series.length; j++) {
          final dx = daysBetween(series[i].date, series[j].date);
          if (dx == 0) continue;
          final s = (series[j].net - series[i].net) / dx;
          lo = min(lo, s);
          hi = max(hi, s);
        }
      }
      final slack = tolerance;
      if (p.perDay < lo - slack || p.perDay > hi + slack) {
        throw StateError('Slope ${p.perDay} outside $lo to $hi');
      }
    },
  );
}
