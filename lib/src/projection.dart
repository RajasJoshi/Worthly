// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Where net worth is heading if its trend holds.
library;

import 'dart:math' as math;

/// The fewest entries a projection is drawn from.
const projectionMinEntries = 4;

/// The fewest days from the first of those entries to the last.
const projectionMinDays = 90;

/// The farthest ahead a projection goes, in days.
const projectionMaxDays = 365;

/// Where net worth is heading: the trend of the entries it was drawn from,
/// carried on from the latest one.
class Projection {
  const Projection({
    required this.entries,
    required this.days,
    required this.perDay,
    required this.from,
    required this.start,
    required this.to,
    required this.value,
  });

  /// How many entries the trend comes from.
  final int entries;

  /// Days from the first of those entries to the last.
  final int days;

  /// How much net worth changed a day, on the trend.
  final double perDay;

  /// The latest entry's date and net worth, where the projection starts.
  final DateTime from;
  final double start;

  /// Where the projection ends, and the net worth it reaches there.
  final DateTime to;
  final double value;

  /// The trend in an average month.
  double get perMonth => perDay * 365.25 / 12;
}

/// Whole days from [a] to [b], counted by calendar date, so a change of
/// clocks doesn't make a day short.
int daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Projects [series] (net worth at each entry, oldest first) forward.
///
/// The trend is the straight line that fits the entries best by least
/// squares, against their dates, so entries logged at uneven gaps count
/// by when they were made, and one unusual entry moves it less than it
/// would move a line through the first and last entries alone. The
/// projection starts at the latest entry and goes on at the trend's pace,
/// as far ahead as the entries go back, and at most [projectionMaxDays].
///
/// Null with fewer than [projectionMinEntries] entries, or when they span
/// fewer than [projectionMinDays] days: so short a history says little
/// about where net worth is heading.
Projection? projectNetWorth(List<({DateTime date, double net})> series) {
  if (series.length < projectionMinEntries) return null;
  final first = series.first.date;
  final last = series.last;
  final days = daysBetween(first, last.date);
  if (days < projectionMinDays) return null;

  final xs = [for (final p in series) daysBetween(first, p.date).toDouble()];
  final ys = [for (final p in series) p.net];
  if (ys.any((y) => !y.isFinite)) return null;
  final n = series.length;
  final mx = xs.reduce((a, b) => a + b) / n;
  final my = ys.reduce((a, b) => a + b) / n;
  var sxx = 0.0, sxy = 0.0;
  for (var i = 0; i < n; i++) {
    sxx += (xs[i] - mx) * (xs[i] - mx);
    sxy += (xs[i] - mx) * (ys[i] - my);
  }
  if (sxx <= 0) return null;
  final perDay = sxy / sxx;

  final ahead = math.min(days, projectionMaxDays);
  final value = last.net + perDay * ahead;
  if (!perDay.isFinite || !value.isFinite) return null;
  final d = last.date;
  return Projection(
    entries: n,
    days: days,
    perDay: perDay,
    from: d,
    start: last.net,
    to: DateTime(d.year, d.month, d.day + ahead),
    value: value,
  );
}

/// [v] rounded to [digits] significant figures, such as 36,47,053 to
/// 36,50,000: a projection is a rough guide, and its last digits would
/// suggest a precision it doesn't have.
double roughly(double v, {int digits = 3}) {
  if (v == 0 || !v.isFinite) return v;
  final magnitude = (math.log(v.abs()) / math.ln10).floor();
  final step = math.pow(10, magnitude - digits + 1).toDouble();
  final r = (v / step).round() * step;
  return r.isFinite ? r : v;
}

/// [days] in words: "45 days", "6 months" or "2.5 years".
String describeDays(int days) {
  if (days < 60) return days == 1 ? '1 day' : '$days days';
  final months = (days / (365.25 / 12)).round();
  if (months < 24) return '$months months';
  final years = days / 365.25;
  final half = (years * 2).round() / 2;
  return half == half.roundToDouble() ? '${half.round()} years' : '$half years';
}
