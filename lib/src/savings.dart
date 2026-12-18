// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// How much of a change in net worth came from money the user added, and
/// how much from growth, and the savings rate.
///
/// Worthly logs balances, not income, so "savings rate" here is the money
/// added per month on average, not a share of pay. Growth is everything
/// else: markets, interest, fees and exchange rates.
library;

import 'calc.dart';
import 'model.dart';

/// The average length of a month in days, for amounts per month.
const daysPerMonth = 365.2425 / 12;

/// [entry]'s money added in [view], at the entry's own rates, or at
/// [fallback]'s when the entry has no rate for it. Null when no money added
/// was recorded or no rate is known.
double? addedIn(Entry entry, String view, {Rates? fallback}) {
  final a = entry.added;
  if (a == null) return null;
  return entry.rates.convert(a.amount, a.currency, view) ??
      fallback?.convert(a.amount, a.currency, view);
}

/// The change in net worth from one entry to the next, split into the
/// money added and growth.
class SavingsPeriod {
  const SavingsPeriod({
    required this.from,
    required this.to,
    required this.before,
    required this.change,
    required this.added,
  });

  final DateTime from;
  final DateTime to;

  /// Net worth at [from].
  final double before;

  /// How net worth changed from [from] to [to].
  final double change;

  /// Money put in, less money taken out, over the period.
  final double added;

  /// The rest of the change: markets, interest, fees and exchange rates.
  double get growth => change - added;

  /// Length of the period in months.
  double get months => to.difference(from).inDays / daysPerMonth;

  /// [growth] as a percentage of what was there to grow: net worth at the
  /// start plus half the money added, as if it came in halfway through.
  /// Null when that is under one unit, as for [growthPercent].
  double? get percent => growthPercent(growth, before + added / 2);
}

/// Saving and growth over the periods in a range that have money added.
class SavingsSummary {
  const SavingsSummary({required this.periods, required this.changes});

  /// The periods with money added, oldest first. Never empty.
  final List<SavingsPeriod> periods;

  /// How many changes from one entry to the next the range holds, with
  /// money added or not. More than [periods] when some entries have none.
  final int changes;

  DateTime get from => periods.first.from;
  DateTime get to => periods.last.to;

  /// True when some changes in the range had no money added, so the totals
  /// cover only part of it.
  bool get partial => periods.length < changes;

  double get added => periods.fold(0.0, (a, p) => a + p.added);
  double get change => periods.fold(0.0, (a, p) => a + p.change);
  double get growth => change - added;

  /// Months covered by [periods].
  double get months => periods.fold(0.0, (a, p) => a + p.months);

  /// The savings rate: money added per month on average. Null when the
  /// periods cover less than four weeks, as one early deposit would then
  /// read as a large monthly amount.
  double? get perMonth => months * daysPerMonth < 28 ? null : added / months;

  /// Growth as a percentage, leaving out money added: each period's
  /// [SavingsPeriod.percent], compounded. Null when any period has none,
  /// such as when net worth was below zero.
  double? get percent {
    var factor = 1.0;
    for (final p in periods) {
      final pc = p.percent;
      if (pc == null) return null;
      factor *= 1 + pc / 100;
    }
    final out = (factor - 1) * 100;
    return out.isFinite ? out : null;
  }
}

/// True when any entry has money added recorded.
bool anyMoneyAdded(List<Entry> entries) => entries.any((e) => e.added != null);

/// Saving and growth across [entries] (oldest first) from [from] on, in
/// [view].
///
/// Entries without all their rates are left out, as on the net worth
/// chart. A change from one charted entry to the next counts when every
/// entry after the first, up to and including the second, has money
/// added, so money recorded on an entry left off the chart isn't lost.
/// Changes without money added are skipped, and [SavingsSummary.partial]
/// says so.
///
/// Null when no change in the range has money added.
SavingsSummary? savingsSummary(
  List<Entry> entries,
  String view, {
  DateTime? from,
}) {
  final inRange = [
    for (final e in entries)
      if (from == null || !e.date.isBefore(from)) e,
  ];
  final periods = <SavingsPeriod>[];
  var changes = 0;
  Entry? start;
  double? startNet;
  // Entries since [start] that aren't charted, whose money added counts
  // toward the next change.
  final between = <Entry>[];
  for (final e in inRange) {
    final net = entryNet(e, view);
    if (net == null) {
      if (start != null) between.add(e);
      continue;
    }
    if (start != null) {
      changes++;
      double? added = 0;
      for (final x in [...between, e]) {
        final a = addedIn(x, view, fallback: e.rates);
        if (a == null) {
          added = null;
          break;
        }
        added = added! + a;
      }
      if (added != null) {
        periods.add(
          SavingsPeriod(
            from: start.date,
            to: e.date,
            before: startNet!,
            change: net - startNet,
            added: added,
          ),
        );
      }
    }
    start = e;
    startNet = net;
    between.clear();
  }
  if (periods.isEmpty) return null;
  return SavingsSummary(periods: periods, changes: changes);
}
