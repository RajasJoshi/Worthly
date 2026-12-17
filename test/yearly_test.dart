// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/yearly.dart';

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
  const loan = Item(
    name: 'Car loan',
    currency: 'USD',
    value: 500,
    type: AssetClass.loan,
  );

  test('no entries, no reports', () {
    expect(yearlyReports(const [], 'USD'), isEmpty);
  });

  test('one entry: a report with no change and no growth', () {
    final r = yearlyReports([
      entry(DateTime(2026, 3, 1), const [cash]),
    ], 'USD').single;
    expect(r.year, 2026);
    expect(r.from, DateTime(2026, 3, 1));
    expect(r.to, DateTime(2026, 3, 1));
    expect(r.start, 1000);
    expect(r.end, 1000);
    expect(r.change.total, 0);
    expect(r.entries, 1);
    expect(r.growth, isNull);
    expect(r.startsInYear, isTrue);
  });

  group('three years', () {
    // 2024: 1,000 cash, then 1,500. 2025: shares bought at 1.08, the euro
    // rises to 1.20 by December, and a car loan comes in. 2026: one entry.
    final entries = [
      entry(DateTime(2024, 3, 1), const [cash], id: 'mar24'),
      entry(DateTime(2024, 11, 1), [cash.copyWith(value: 1500)], id: 'nov24'),
      entry(DateTime(2025, 6, 1), [
        cash.copyWith(value: 1500),
        shares,
      ], id: 'jun25'),
      entry(
        DateTime(2025, 12, 20),
        [cash.copyWith(value: 2000), shares, loan],
        rates: usdBase(eur: 1.20),
        id: 'dec25',
      ),
      entry(
        DateTime(2026, 2, 1),
        [cash.copyWith(value: 2000), shares, loan.copyWith(value: 400)],
        rates: usdBase(eur: 1.20),
        id: 'feb26',
      ),
    ];
    final reports = yearlyReports(entries, 'USD');

    test('newest first, one per year', () {
      expect([for (final r in reports) r.year], [2026, 2025, 2024]);
      expect([for (final r in reports) r.entries], [1, 2, 2]);
    });

    test('the first year starts at its first entry', () {
      final r = reports.last;
      expect(r.startsInYear, isTrue);
      expect(r.from, DateTime(2024, 3, 1));
      expect(r.to, DateTime(2024, 11, 1));
      expect(r.change.total, 500);
      expect(r.percent, closeTo(50, 1e-9));
    });

    test('later years start at the last entry of the year before', () {
      final r = reports[1];
      expect(r.startsInYear, isFalse);
      expect(r.from, DateTime(2024, 11, 1));
      expect(r.to, DateTime(2025, 12, 20));
      expect(r.start, 1500);
      // 2,000 cash + 1,200 shares − 500 loan.
      expect(r.end, closeTo(2700, 1e-9));
      expect(r.change.total, closeTo(1200, 1e-9));
      // Shares bought at 1.08 (+1,080), then the euro added 120.
      expect(r.change.rates, closeTo(120, 1e-9));
      expect(r.change.balances, closeTo(1080, 1e-9));
      expect(r.percent, closeTo(80, 1e-9));
    });

    test('a single entry after an earlier year still has a change', () {
      final r = reports.first;
      expect(r.from, DateTime(2025, 12, 20));
      expect(r.growth, isNotNull);
      expect(r.change.total, closeTo(100, 1e-9));
      expect(r.growth!.of(AssetClass.loan)!.change, closeTo(100, 1e-9));
    });

    test('the years add up to the change over all entries', () {
      final sum = reports.fold(0.0, (a, r) => a + r.change.total);
      final first = entryNet(entries.first, 'USD')!;
      final last = entryNet(entries.last, 'USD')!;
      expect(sum, closeTo(last - first, 1e-9));
    });

    test('growth by type adds up to the year', () {
      final g = reports[1].growth!;
      final types = g.all.fold(0.0, (a, t) => a + t.change);
      expect(types, closeTo(reports[1].change.total, 1e-9));
      expect(g.of(AssetClass.cash)!.change, closeTo(500, 1e-9));
      expect(g.of(AssetClass.stocks)!.change, closeTo(1200, 1e-9));
      expect(g.of(AssetClass.stocks)!.rates, closeTo(120, 1e-9));
      // The new loan took 500 off net worth.
      expect(g.of(AssetClass.loan)!.change, closeTo(-500, 1e-9));
      expect(g.of(AssetClass.loan)!.percent, isNull);
    });

    test('other view currencies give the same years', () {
      final inr = yearlyReports(entries, 'INR');
      expect([for (final r in inr) r.year], [2026, 2025, 2024]);
      expect(inr.last.change.total, closeTo(500 * 92, 1e-6));
    });
  });

  test('a year with no entries is skipped and the gap is measured', () {
    final reports = yearlyReports([
      entry(DateTime(2023, 12, 1), const [cash]),
      entry(DateTime(2025, 4, 1), [cash.copyWith(value: 1300)]),
    ], 'USD');
    expect([for (final r in reports) r.year], [2025, 2023]);
    expect(reports.first.from, DateTime(2023, 12, 1));
    expect(reports.first.change.total, 300);
  });

  test('entries without rates are left out', () {
    final noRates = Rates(base: 'USD', values: const {});
    final reports = yearlyReports([
      entry(DateTime(2024, 6, 1), const [cash]),
      entry(DateTime(2025, 1, 5), const [shares], rates: noRates),
      entry(DateTime(2025, 6, 1), [cash.copyWith(value: 1100)]),
      entry(DateTime(2026, 1, 5), const [shares], rates: noRates),
    ], 'USD');
    // 2026 has only an entry without rates.
    expect([for (final r in reports) r.year], [2025, 2024]);
    expect(reports.first.entries, 1);
    expect(reports.first.from, DateTime(2024, 6, 1));
    expect(reports.first.change.total, 100);
  });

  test('no percentage from a negative start', () {
    final reports = yearlyReports([
      entry(DateTime(2024, 6, 1), const [loan]),
      entry(DateTime(2025, 6, 1), [cash.copyWith(value: 200)]),
    ], 'USD');
    expect(reports.first.start, -500);
    expect(reports.first.change.total, 700);
    expect(reports.first.percent, isNull);
  });
}
