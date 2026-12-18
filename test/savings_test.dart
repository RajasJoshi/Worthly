// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/savings.dart';

import 'helpers.dart';

Item _cash(double v, [String currency = 'USD']) =>
    Item(name: 'Cash', currency: currency, value: v, type: AssetClass.cash);

Item _fund(double v) =>
    Item(name: 'Fund', currency: 'USD', value: v, type: AssetClass.stocks);

void main() {
  test('splits each change into money added and growth', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(1000), _fund(9000)]),
      entry(DateTime(2026, 2, 1), [
        _cash(1200),
        _fund(9500),
      ], added: const MoneyAdded(500, 'USD')),
      entry(DateTime(2026, 3, 1), [
        _cash(1400),
        _fund(9100),
      ], added: const MoneyAdded(400, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.periods, hasLength(2));
    expect(s.partial, isFalse);
    expect(s.from, DateTime(2026, 1, 1));
    expect(s.to, DateTime(2026, 3, 1));
    expect(s.added, 900);
    expect(s.change, 500);
    expect(s.growth, -400);
    expect(s.periods.first.growth, 200);
    expect(s.periods.last.growth, -600);
  });

  test('the savings rate is money added per month', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(1000)]),
      entry(DateTime(2026, 7, 2), [
        _cash(4000),
      ], added: const MoneyAdded(3000, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    // 182 days is just under six months.
    expect(s.months, closeTo(5.98, 0.01));
    expect(s.perMonth, closeTo(501.7, 0.1));
    expect(s.growth, 0);
    expect(s.percent, 0);
  });

  test('no savings rate for under four weeks', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(1000)]),
      entry(DateTime(2026, 1, 20), [
        _cash(2000),
      ], added: const MoneyAdded(1000, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.added, 1000);
    expect(s.perMonth, isNull);
  });

  test('growth percentage leaves out money added and compounds', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_fund(1000)]),
      // 100 added halfway: growth 50 on 1000 + 50 = 1050, so +4.76%.
      entry(DateTime(2026, 2, 1), [
        _fund(1150),
      ], added: const MoneyAdded(100, 'USD')),
      // Nothing added: 1150 to 1265 is +10%.
      entry(DateTime(2026, 3, 1), [
        _fund(1265),
      ], added: const MoneyAdded(0, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.periods.first.percent, closeTo(50 / 1050 * 100, 1e-9));
    expect(s.periods.last.percent, closeTo(10, 1e-9));
    expect(s.percent, closeTo(((1 + 50 / 1050) * 1.1 - 1) * 100, 1e-9));
  });

  test('money taken out counts against money added', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(5000)]),
      entry(DateTime(2026, 2, 1), [
        _cash(3100),
      ], added: const MoneyAdded(-2000, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.added, -2000);
    expect(s.growth, 100);
  });

  test('entries without money added are left out and the summary says so', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(1000)]),
      entry(DateTime(2026, 2, 1), [_cash(1500)]),
      entry(DateTime(2026, 3, 1), [
        _cash(1800),
      ], added: const MoneyAdded(200, 'USD')),
      entry(DateTime(2026, 4, 1), [_cash(2500)]),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.changes, 3);
    expect(s.periods, hasLength(1));
    expect(s.partial, isTrue);
    expect(s.from, DateTime(2026, 2, 1));
    expect(s.to, DateTime(2026, 3, 1));
    expect(s.change, 300);
    expect(s.growth, 100);
  });

  test('nothing when no entry has money added', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(1000)]),
      entry(DateTime(2026, 2, 1), [_cash(1500)]),
    ];
    expect(anyMoneyAdded(entries), isFalse);
    expect(savingsSummary(entries, 'USD'), isNull);
    expect(savingsSummary(const [], 'USD'), isNull);
  });

  test('money added on the first entry has nothing to count against', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [
        _cash(1000),
      ], added: const MoneyAdded(1000, 'USD')),
    ];
    expect(anyMoneyAdded(entries), isTrue);
    expect(savingsSummary(entries, 'USD'), isNull);
  });

  test('converts money added at the entry\'s own rates', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(92000, 'INR')]),
      entry(DateTime(2026, 2, 1), [
        _cash(184000, 'INR'),
      ], added: const MoneyAdded(46000, 'INR')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.added, closeTo(500, 1e-9));
    expect(s.change, closeTo(1000, 1e-9));
    expect(s.growth, closeTo(500, 1e-9));
  });

  test('money added on an entry without rates counts toward the next', () {
    final entries = [
      entry(DateTime(2026, 1, 1), [_cash(1000)]),
      entry(
        DateTime(2026, 2, 1),
        [_cash(500, 'EUR')],
        rates: const Rates(base: 'USD'),
        added: const MoneyAdded(100, 'EUR'),
      ),
      entry(DateTime(2026, 3, 1), [
        _cash(1500),
      ], added: const MoneyAdded(200, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.changes, 1);
    expect(s.periods.single.from, DateTime(2026, 1, 1));
    // 100 EUR at the March entry's 1.08, plus 200.
    expect(s.added, closeTo(308, 1e-9));
  });

  test('the range starts the summary at its first entry', () {
    final entries = [
      entry(DateTime(2025, 1, 1), [_cash(100)]),
      entry(DateTime(2025, 6, 1), [
        _cash(1000),
      ], added: const MoneyAdded(800, 'USD')),
      entry(DateTime(2026, 1, 1), [
        _cash(1500),
      ], added: const MoneyAdded(400, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD', from: DateTime(2025, 3, 1))!;
    expect(s.periods.single.from, DateTime(2025, 6, 1));
    expect(s.added, 400);
  });

  test('no growth percentage while net worth is below zero', () {
    final entries = [
      entry(DateTime(2026, 1, 1), const [
        Item(name: 'Loan', currency: 'USD', value: 5000, type: AssetClass.loan),
      ]),
      entry(DateTime(2026, 2, 1), const [
        Item(name: 'Loan', currency: 'USD', value: 4000, type: AssetClass.loan),
      ], added: const MoneyAdded(1000, 'USD')),
    ];
    final s = savingsSummary(entries, 'USD')!;
    expect(s.growth, 0);
    expect(s.percent, isNull);
  });
}
