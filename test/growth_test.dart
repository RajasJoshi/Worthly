// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/growth.dart';
import 'package:worthly/src/model.dart';

import 'helpers.dart';

void main() {
  const cash = Item(
    name: 'Cash',
    currency: 'USD',
    value: 1000,
    type: AssetClass.cash,
  );
  const shares = Item(
    name: 'Shares',
    currency: 'EUR',
    value: 1000,
    type: AssetClass.stocks,
  );
  const mortgage = Item(
    name: 'Home loan',
    currency: 'USD',
    value: 5000,
    type: AssetClass.mortgage,
  );
  const card = Item(
    name: 'Card',
    currency: 'USD',
    value: 200,
    type: AssetClass.card,
  );

  // Sep: euro at 1.08. Oct: 200 more cash, 100 more shares, 200 off the
  // mortgage, euro at 1.10. Nov: a card balance, euro down to 1.00.
  final entries = [
    entry(DateTime(2026, 9, 1), const [cash, shares, mortgage], id: 'sep'),
    entry(
      DateTime(2026, 10, 1),
      [
        cash.copyWith(value: 1200),
        shares.copyWith(value: 1100),
        mortgage.copyWith(value: 4800),
      ],
      rates: usdBase(eur: 1.10),
      id: 'oct',
    ),
    entry(
      DateTime(2026, 11, 1),
      [
        cash.copyWith(value: 1200),
        shares.copyWith(value: 1100),
        mortgage.copyWith(value: 4800),
        card,
      ],
      rates: usdBase(eur: 1.00),
      id: 'nov',
    ),
  ];

  test('each type grows, split into balances and exchange rates', () {
    final g = growthByType(entries, 'USD')!;
    expect(g.from, DateTime(2026, 9, 1));
    expect(g.to, DateTime(2026, 11, 1));

    final stocks = g.of(AssetClass.stocks)!;
    expect(stocks.series.map((p) => p.net), [
      closeTo(1080, 1e-9),
      closeTo(1210, 1e-9),
      closeTo(1100, 1e-9),
    ]);
    // 100 more euros at 1.08 in October; no new euros in November.
    expect(stocks.balances, closeTo(108, 1e-9));
    // +22 as the euro rose, then −110 as it fell.
    expect(stocks.rates, closeTo(-88, 1e-9));
    expect(stocks.change, closeTo(20, 1e-9));
    expect(stocks.percent, closeTo(20 / 1080 * 100, 1e-9));

    final cashGrowth = g.of(AssetClass.cash)!;
    expect(cashGrowth.balances, closeTo(200, 1e-9));
    expect(cashGrowth.rates, closeTo(0, 1e-9));
    expect(cashGrowth.percent, closeTo(20, 1e-9));
  });

  test('a debt paid down raises net worth and has no percentage', () {
    final g = growthByType(entries, 'USD')!;
    final m = g.of(AssetClass.mortgage)!;
    expect(m.start, 5000);
    expect(m.end, 4800);
    expect(m.change, closeTo(200, 1e-9));
    expect(m.percent, isNull);

    // A card balance that started in November lowers net worth.
    final c = g.of(AssetClass.card)!;
    expect(c.series.map((p) => p.net), [0, 0, 200]);
    expect(c.change, closeTo(-200, 1e-9));
    expect(g.owed.map((t) => t.type), [AssetClass.mortgage, AssetClass.card]);
    expect(g.owned.map((t) => t.type), [AssetClass.cash, AssetClass.stocks]);
  });

  test('the types add up to the change in net worth', () {
    final g = growthByType(entries, 'USD')!;
    // −2920 in September to −2700 in November.
    expect(g.startNet, closeTo(-2920, 1e-9));
    expect(g.net.total, closeTo(220, 1e-9));
    expect(g.net.balances, closeTo(108 + 200 + 200 - 200, 1e-9));
    expect(g.net.rates, closeTo(-88, 1e-9));
    final sum = g.all.fold(0.0, (a, t) => a + t.change);
    expect(sum, closeTo(g.net.total, 1e-9));
  });

  test('over two entries the split matches the Log', () {
    final last = entries.sublist(1);
    final g = growthByType(last, 'USD')!;
    final split = changeBetween(last[0], last[1], 'USD')!;
    expect(g.net.total, closeTo(split.total, 1e-9));
    expect(g.net.balances, closeTo(split.balances, 1e-9));
    expect(g.net.rates, closeTo(split.rates, 1e-9));
  });

  test('the range starts on its date and needs two entries', () {
    final g = growthByType(entries, 'USD', from: DateTime(2026, 10, 1))!;
    expect(g.from, DateTime(2026, 10, 1));
    expect(g.of(AssetClass.stocks)!.series, hasLength(2));
    expect(growthByType(entries, 'USD', from: DateTime(2026, 10, 2)), isNull);
    expect(growthByType(entries.take(1).toList(), 'USD'), isNull);
  });

  test('entries without rates are left out, as on the chart', () {
    final noRates = entry(DateTime(2026, 10, 15), const [
      cash,
      shares,
    ], rates: const Rates(base: 'USD'));
    final g = growthByType([...entries, noRates]..sort(_byDate), 'USD')!;
    expect(g.of(AssetClass.stocks)!.series, hasLength(3));
  });

  test('a currency new in an entry counts as balances', () {
    final a = entry(DateTime(2026, 1, 1), const [
      cash,
    ], rates: const Rates(base: 'USD'));
    final b = entry(DateTime(2026, 2, 1), const [
      cash,
      Item(name: 'Pounds', currency: 'GBP', value: 100, type: AssetClass.cash),
    ]);
    final g = growthByType([a, b], 'USD')!;
    final c = g.of(AssetClass.cash)!;
    expect(c.balances, closeTo(125, 1e-9));
    expect(c.rates, closeTo(0, 1e-9));
  });

  test('another view currency', () {
    final g = growthByType(entries, 'EUR')!;
    final usd = growthByType(entries, 'USD')!;
    // Shares are in euros, so in euros they only grew by what was added.
    expect(g.of(AssetClass.stocks)!.change, closeTo(100, 1e-9));
    expect(g.of(AssetClass.stocks)!.rates, closeTo(0, 1e-9));
    final sum = g.all.fold(0.0, (a, t) => a + t.change);
    expect(sum, closeTo(g.net.total, 1e-9));
    expect(usd.net.total, isNot(closeTo(g.net.total, 1e-6)));
  });

  test('an item moved to another type shows in both', () {
    final a = entry(DateTime(2026, 1, 1), const [cash]);
    final b = entry(DateTime(2026, 2, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1000, type: AssetClass.bonds),
    ]);
    final g = growthByType([a, b], 'USD')!;
    expect(g.of(AssetClass.cash)!.change, -1000);
    expect(g.of(AssetClass.bonds)!.change, 1000);
    expect(g.of(AssetClass.bonds)!.percent, isNull);
    expect(g.net.total, 0);
  });
}

int _byDate(Entry a, Entry b) => a.date.compareTo(b.date);
