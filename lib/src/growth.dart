// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// How each type, such as stocks or a mortgage, grew over a range of
/// entries, and how much of that came from the balances themselves and how
/// much from exchange rates.
library;

import 'calc.dart';
import 'model.dart';

/// One type's growth over a range of entries.
class TypeGrowth {
  const TypeGrowth({
    required this.type,
    required this.series,
    required this.balances,
    required this.rates,
  });

  final AssetClass type;

  /// The type's total at each entry in the range, oldest first, at that
  /// entry's own rates. Always zero or more, also for debts, so a mortgage
  /// being paid off goes down.
  final List<({DateTime date, double net})> series;

  /// What the balances themselves did to net worth over the range: money
  /// in and out and market moves, valued as if rates had stood still from
  /// one entry to the next. For a debt, paying it down counts as a rise.
  final double balances;

  /// What exchange rates did to net worth over the range.
  final double rates;

  double get start => series.first.net;
  double get end => series.last.net;

  /// What this type did to net worth over the range: [balances] plus
  /// [rates]. For an asset this is [end] minus [start]; for a debt it is
  /// [start] minus [end].
  double get change => balances + rates;

  bool get owed => type.owed;

  /// The change as a percentage of where the type started, or null for a
  /// debt, or when the type started at nothing (see [growthPercent]).
  double? get percent => owed ? null : growthPercent(change, start);
}

/// Every type's growth over a range of entries.
class GrowthByType {
  const GrowthByType({
    required this.from,
    required this.to,
    required this.startNet,
    required this.net,
    required this.owned,
    required this.owed,
  });

  /// Dates of the first and last entries in the range that have rates.
  final DateTime from;
  final DateTime to;

  /// Net worth at [from].
  final double startNet;

  /// How net worth changed from [from] to [to]: the sum of every type's
  /// change, and of their balance and rate parts.
  final ChangeSplit net;

  /// Asset types held at any point in the range, largest now first.
  final List<TypeGrowth> owned;

  /// Debt types owed at any point in the range, largest now first.
  final List<TypeGrowth> owed;

  List<TypeGrowth> get all => [...owned, ...owed];

  TypeGrowth? of(AssetClass type) {
    for (final g in all) {
      if (g.type == type) return g;
    }
    return null;
  }
}

/// Each type's total in [entry], in [view], at the entry's own rates. Null
/// when a rate is missing.
Map<AssetClass, double>? totalsByType(Entry entry, String view) {
  final out = <AssetClass, double>{};
  for (final item in entry.items) {
    final v = entry.rates.convert(item.value, item.currency, view);
    if (v == null) return null;
    out[item.type] = (out[item.type] ?? 0) + v;
  }
  return out;
}

/// How each type grew across [entries] (oldest first) from [from] on, in
/// [view].
///
/// Entries without all their rates are left out, as on the net worth
/// chart. Between each entry and the next, the balance part values both
/// entries' items at the earlier entry's rates, as [changeBetween] does,
/// and the rest of the change is put down to rates. The parts are added up
/// over the range, so a type's balance and rate parts always add up to its
/// whole change, and the types' changes add up to the change in net worth.
///
/// Null when the range has fewer than two entries with rates.
GrowthByType? growthByType(List<Entry> entries, String view, {DateTime? from}) {
  final points = <({Entry entry, Map<AssetClass, double> totals})>[];
  for (final e in entries) {
    if (from != null && e.date.isBefore(from)) continue;
    final t = totalsByType(e, view);
    if (t != null) points.add((entry: e, totals: t));
  }
  if (points.length < 2) return null;

  final types = <AssetClass>{
    for (final p in points)
      for (final e in p.totals.entries)
        if (e.value != 0) e.key,
  };
  final balances = {for (final t in types) t: 0.0};

  for (var i = 1; i < points.length; i++) {
    final previous = points[i - 1].entry;
    final current = points[i].entry;
    // At the previous entry's rates, or the current one's for a currency
    // the previous entry didn't have.
    double atOldRates(Item item) =>
        previous.rates.convert(item.signedValue, item.currency, view) ??
        current.rates.convert(item.signedValue, item.currency, view)!;
    for (final item in previous.items) {
      if (types.contains(item.type)) {
        balances[item.type] = balances[item.type]! - atOldRates(item);
      }
    }
    for (final item in current.items) {
      if (types.contains(item.type)) {
        balances[item.type] = balances[item.type]! + atOldRates(item);
      }
    }
  }

  TypeGrowth growthOf(AssetClass type) {
    final series = [
      for (final p in points) (date: p.entry.date, net: p.totals[type] ?? 0),
    ];
    final whole = type.owed
        ? series.first.net - series.last.net
        : series.last.net - series.first.net;
    return TypeGrowth(
      type: type,
      series: series,
      balances: balances[type]!,
      rates: whole - balances[type]!,
    );
  }

  int largestFirst(TypeGrowth a, TypeGrowth b) {
    var c = b.end.compareTo(a.end);
    if (c == 0) c = b.start.compareTo(a.start);
    return c != 0 ? c : a.type.index.compareTo(b.type.index);
  }

  final all = [for (final t in types) growthOf(t)];
  final owned = all.where((g) => !g.owed).toList()..sort(largestFirst);
  final owed = all.where((g) => g.owed).toList()..sort(largestFirst);

  double sum(double Function(TypeGrowth) f) =>
      all.fold(0.0, (a, g) => a + f(g));
  final startNet = entryNet(points.first.entry, view)!;
  final endNet = entryNet(points.last.entry, view)!;
  return GrowthByType(
    from: points.first.entry.date,
    to: points.last.entry.date,
    startNet: startNet,
    net: ChangeSplit(endNet - startNet, sum((g) => g.balances)),
    owned: owned,
    owed: owed,
  );
}
