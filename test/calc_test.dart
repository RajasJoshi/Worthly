// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:worthly/src/calc.dart';
import 'package:worthly/src/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final cash = const Item(name: 'Cash', currency: 'USD', value: 1000);
  final euros = const Item(name: 'Savings', currency: 'EUR', value: 1000);
  final loan = const Item(
    name: 'Loan',
    currency: 'USD',
    value: 300,
    owed: true,
  );

  test('totals convert at the entry rates and subtract debts', () {
    final e = entry(DateTime(2026, 1, 1), [cash, euros, loan]);
    final t = entryTotals(e, 'USD')!;
    expect(t.owned, closeTo(2080, 1e-9));
    expect(t.owed, 300);
    expect(t.net, closeTo(1780, 1e-9));
    // Another view currency.
    expect(entryNet(e, 'EUR'), closeTo(1780 / 1.08, 1e-9));
  });

  test('a missing rate gives no total', () {
    final e = entry(DateTime(2026, 1, 1), [
      cash,
      euros,
    ], rates: const Rates(base: 'USD'));
    expect(entryTotals(e, 'USD'), isNull);
  });

  test('change is split into balances and exchange rates', () {
    final a = entry(DateTime(2026, 1, 1), [cash, euros]);
    // Euro rises from 1.08 to 1.10, and 100 more dollars of cash.
    final b = entry(DateTime(2026, 2, 1), [
      cash.copyWith(value: 1100),
      euros,
    ], rates: usdBase(eur: 1.10));
    final s = changeBetween(a, b, 'USD')!;
    expect(s.total, closeTo(120, 1e-9));
    expect(s.balances, closeTo(100, 1e-9));
    expect(s.rates, closeTo(20, 1e-9));
  });

  test('a new currency is valued at the new rates', () {
    final a = entry(DateTime(2026, 1, 1), [
      cash,
    ], rates: const Rates(base: 'USD'));
    final b = entry(DateTime(2026, 2, 1), [cash, euros]);
    final s = changeBetween(a, b, 'USD')!;
    expect(s.balances, closeTo(1080, 1e-9));
    expect(s.rates, closeTo(0, 1e-9));
  });

  test('chart series skips entries without rates and respects the range', () {
    final entries = [
      entry(DateTime(2025, 1, 1), [cash]),
      entry(DateTime(2026, 6, 1), [euros], rates: const Rates(base: 'USD')),
      entry(DateTime(2026, 11, 1), [cash]),
    ];
    expect(chartSeries(entries, 'USD').length, 2);
    final from = rangeStart(ChartRange.sixMonths, DateTime(2026, 12, 14));
    expect(chartSeries(entries, 'USD', from: from).length, 1);
  });

  test('breakdown by currency and the 1% sensitivity', () {
    final e = entry(DateTime(2026, 1, 1), [cash, euros, loan]);
    final b = breakdownOf(e, 'USD')!;
    expect(b.byCurrency.first.currency, 'EUR');
    expect(b.onePercent('EUR'), closeTo(10.8, 1e-9));
    expect(b.onePercent('USD'), closeTo(7, 1e-9));
    expect(b.owned.first.item.name, 'Savings');
    expect(b.owed.single.item.name, 'Loan');
    final shares = b.byCurrency.fold(0.0, (a, s) => a + s.share);
    expect(shares, closeTo(1, 1e-9));
  });
}
