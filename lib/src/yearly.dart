// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// A report for each calendar year: where net worth started and ended, how
/// it changed and how each type grew.
library;

import 'calc.dart';
import 'growth.dart';
import 'model.dart';

/// One calendar year, from the entries already logged.
class YearReport {
  const YearReport({
    required this.year,
    required this.from,
    required this.to,
    required this.start,
    required this.end,
    required this.change,
    required this.entries,
    required this.growth,
  });

  final int year;

  /// The entry the year is measured from: the last entry of an earlier
  /// year, so that one year ends where the next starts, or this year's
  /// first entry when nothing came before it.
  final DateTime from;

  /// This year's last entry.
  final DateTime to;

  /// Net worth at [from] and at [to].
  final double start;
  final double end;

  /// How net worth changed from [from] to [to], split into what the
  /// balances did and what exchange rates did.
  final ChangeSplit change;

  /// Entries in this year that have rates. Entries without them are left
  /// out, as on the chart.
  final int entries;

  /// How each type grew from [from] to [to]. Null when only one entry is
  /// measured, as in the first year with a single entry.
  final GrowthByType? growth;

  /// True when [from] is in this year, so the year has no entry from the
  /// year before to start from.
  bool get startsInYear => from.year == year;

  /// The change as a percentage of [start], or null as [growthPercent]
  /// says.
  double? get percent => growthPercent(change.total, start);
}

/// A report for every year that has an entry with rates, newest first.
///
/// Entries are oldest first, as in the app. Each year runs from the last
/// entry with rates before it to its own last entry with rates, so the
/// years' changes add up to the change over all entries. A year without
/// entries is left out, and the next year runs from the last entry before
/// the gap.
List<YearReport> yearlyReports(List<Entry> entries, String view) {
  final byYear = <int, List<({Entry entry, double net})>>{};
  for (final e in entries) {
    final net = entryNet(e, view);
    if (net == null) continue;
    byYear.putIfAbsent(e.date.year, () => []).add((entry: e, net: net));
  }
  final years = byYear.keys.toList()..sort();

  final out = <YearReport>[];
  ({Entry entry, double net})? before;
  for (final y in years) {
    final points = byYear[y]!
      ..sort((a, b) => a.entry.date.compareTo(b.entry.date));
    final measured = [?before, ...points];
    final first = measured.first;
    final last = measured.last;
    final growth = measured.length < 2
        ? null
        : growthByType([for (final p in measured) p.entry], view);
    out.add(
      YearReport(
        year: y,
        from: first.entry.date,
        to: last.entry.date,
        start: first.net,
        end: last.net,
        change:
            growth?.net ??
            ChangeSplit(last.net - first.net, last.net - first.net),
        entries: points.length,
        growth: growth,
      ),
    );
    before = points.last;
  }
  return out.reversed.toList();
}
