// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Totals, the change between entries and the breakdown by currency and
/// by type.
library;

import 'model.dart';

class Totals {
  const Totals(this.owned, this.owed);
  final double owned;
  final double owed;
  double get net => owned - owed;
}

/// Totals of [entry] in [view], at the entry's own rates. Null when a rate
/// the entry needs is missing.
Totals? entryTotals(Entry entry, String view) {
  var owned = 0.0, owed = 0.0;
  for (final item in entry.items) {
    final v = entry.rates.convert(item.value, item.currency, view);
    if (v == null) return null;
    if (item.owed) {
      owed += v;
    } else {
      owned += v;
    }
  }
  return Totals(owned, owed);
}

double? entryNet(Entry entry, String view) => entryTotals(entry, view)?.net;

/// How the net worth changed between two entries, split into what came
/// from the balances themselves (money in and out, market moves) and what
/// came from exchange rates.
class ChangeSplit {
  const ChangeSplit(this.total, this.balances);
  final double total;
  final double balances;
  double get rates => total - balances;
}

/// The change from [previous] to [current], in [view].
///
/// The balance part values both entries' items at the previous entry's
/// rates, so it shows what changed if rates had stood still. A currency the
/// previous entry had no rate for is valued at the current entry's rates.
ChangeSplit? changeBetween(Entry previous, Entry current, String view) {
  final before = entryNet(previous, view);
  final after = entryNet(current, view);
  if (before == null || after == null) return null;

  double? atOldRates(Item item) =>
      previous.rates.convert(item.signedValue, item.currency, view) ??
      current.rates.convert(item.signedValue, item.currency, view);

  var oldSum = 0.0, newSum = 0.0;
  for (final item in previous.items) {
    final v = atOldRates(item);
    if (v == null) return null;
    oldSum += v;
  }
  for (final item in current.items) {
    final v = atOldRates(item);
    if (v == null) return null;
    newSum += v;
  }
  return ChangeSplit(after - before, newSum - oldSum);
}

/// [change] as a percentage of [before], the net worth it started from:
/// +10 means a tenth more than before.
///
/// Null when [before] is zero or below, or under one whole unit, which is
/// what totals show. Growth from nothing has no percentage, and a share of
/// a negative net worth would point the wrong way: going from −1,000 to
/// −500 is better, but is −50% of where it started.
double? growthPercent(double change, double before) {
  if (!change.isFinite || !before.isFinite || before < 0.5) return null;
  final p = change / before * 100;
  return p.isFinite ? p : null;
}

/// The entry before [entry] in [entries] (oldest first) that has a total,
/// or null.
Entry? previousEntry(List<Entry> entries, Entry entry, String view) {
  final i = entries.indexWhere((e) => e.id == entry.id);
  for (var j = (i < 0 ? entries.length : i) - 1; j >= 0; j--) {
    if (entryNet(entries[j], view) != null) return entries[j];
  }
  return null;
}

/// Entries that can be charted (all rates known), oldest first.
List<({DateTime date, double net})> chartSeries(
  List<Entry> entries,
  String view, {
  DateTime? from,
}) {
  final out = <({DateTime date, double net})>[];
  for (final e in entries) {
    if (from != null && e.date.isBefore(from)) continue;
    final net = entryNet(e, view);
    if (net != null) out.add((date: e.date, net: net));
  }
  return out;
}

enum ChartRange { sixMonths, oneYear, all }

DateTime? rangeStart(ChartRange range, DateTime today) => switch (range) {
  ChartRange.sixMonths => DateTime(today.year, today.month - 6, today.day),
  ChartRange.oneYear => DateTime(today.year - 1, today.month, today.day),
  ChartRange.all => null,
};

class CurrencyShare {
  const CurrencyShare(this.currency, this.net, this.share);
  final String currency;

  /// Net amount held in this currency, converted to the view currency.
  final double net;

  /// Share of the gross (owned plus owed) in this currency, from 0 to 1.
  final double share;
}

class ItemShare {
  const ItemShare(this.item, this.inView, this.share);
  final Item item;
  final double inView;
  final double share;
}

/// How much of one type an entry holds.
class ClassShare {
  const ClassShare(
    this.type,
    this.inView,
    this.share,
    this.count, {
    this.parts = const [],
  });
  final AssetClass type;

  /// Total of this type, converted to the view currency. Always zero or
  /// more, also for debts.
  final double inView;

  /// Share of what is owned (for an asset type) or of what is owed (for a
  /// debt type), from 0 to 1.
  final double share;

  /// Number of items of this type.
  final int count;

  /// Totals by account type within this type, largest first, such as
  /// fixed deposits and Cash ISAs within cash. Items with no account type
  /// make one part with a null kind. Empty when no item has an account
  /// type.
  final List<KindShare> parts;
}

class KindShare {
  const KindShare(this.kind, this.inView, this.count);

  /// Null for the items that have only the broad type.
  final AccountKind? kind;
  final double inView;
  final int count;
}

class Breakdown {
  const Breakdown({
    required this.byCurrency,
    required this.ownedByType,
    required this.owedByType,
    required this.owned,
    required this.owed,
    required this.totals,
  });

  /// Largest net first.
  final List<CurrencyShare> byCurrency;

  /// Asset types held, largest first.
  final List<ClassShare> ownedByType;

  /// Debt types held, largest first.
  final List<ClassShare> owedByType;

  final List<ItemShare> owned;
  final List<ItemShare> owed;
  final Totals totals;

  /// How much the net worth moves, in the view currency, if [currency]
  /// moves 1% against the view currency.
  double onePercent(String currency) {
    for (final c in byCurrency) {
      if (c.currency == currency) return c.net * 0.01;
    }
    return 0;
  }
}

Breakdown? breakdownOf(Entry entry, String view) {
  final totals = entryTotals(entry, view);
  if (totals == null) return null;
  final net = <String, double>{};
  final gross = <String, double>{};
  final owned = <ItemShare>[];
  final owed = <ItemShare>[];
  for (final item in entry.items) {
    final v = entry.rates.convert(item.value, item.currency, view)!;
    net[item.currency] = (net[item.currency] ?? 0) + (item.owed ? -v : v);
    gross[item.currency] = (gross[item.currency] ?? 0) + v;
    if (item.owed) {
      owed.add(ItemShare(item, v, totals.owed == 0 ? 0 : v / totals.owed));
    } else {
      owned.add(ItemShare(item, v, totals.owned == 0 ? 0 : v / totals.owned));
    }
  }
  final allGross = gross.values.fold(0.0, (a, b) => a + b);
  final byCurrency = [
    for (final c in net.keys)
      CurrencyShare(c, net[c]!, allGross == 0 ? 0 : gross[c]! / allGross),
  ]..sort((a, b) => b.net.compareTo(a.net));
  owned.sort((a, b) => b.inView.compareTo(a.inView));
  owed.sort((a, b) => b.inView.compareTo(a.inView));
  return Breakdown(
    byCurrency: byCurrency,
    ownedByType: _byType(owned, totals.owned),
    owedByType: _byType(owed, totals.owed),
    owned: owned,
    owed: owed,
    totals: totals,
  );
}

List<ClassShare> _byType(List<ItemShare> items, double total) {
  final byType = <AssetClass, List<ItemShare>>{};
  for (final i in items) {
    byType.putIfAbsent(i.item.type, () => []).add(i);
  }
  ClassShare share(AssetClass t, List<ItemShare> rows) {
    final sum = rows.fold(0.0, (a, r) => a + r.inView);
    final byKind = <AccountKind?, List<ItemShare>>{};
    for (final r in rows) {
      byKind.putIfAbsent(r.item.kind, () => []).add(r);
    }
    final parts = byKind.keys.every((k) => k == null)
        ? <KindShare>[]
        : [
            for (final e in byKind.entries)
              KindShare(
                e.key,
                e.value.fold(0.0, (a, r) => a + r.inView),
                e.value.length,
              ),
          ];
    parts.sort((a, b) => b.inView.compareTo(a.inView));
    return ClassShare(
      t,
      sum,
      total == 0 ? 0 : sum / total,
      rows.length,
      parts: parts,
    );
  }

  return [for (final e in byType.entries) share(e.key, e.value)]..sort((a, b) {
    final bySize = b.inView.compareTo(a.inView);
    return bySize != 0 ? bySize : a.type.index.compareTo(b.type.index);
  });
}
