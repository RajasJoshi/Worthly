// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/projection.dart';

typedef _Point = ({DateTime date, double net});

/// Points [days] after 1 Jan 2026, with net worth from [net].
List<_Point> _at(List<int> days, double Function(int day) net) => [
  for (final d in days) (date: DateTime(2026, 1, 1 + d), net: net(d)),
];

void main() {
  group('projectNetWorth', () {
    test('needs four entries', () {
      expect(projectNetWorth(const []), isNull);
      expect(projectNetWorth(_at([0, 100, 200], (d) => 1000.0 + d)), isNull);
      expect(
        projectNetWorth(_at([0, 100, 200, 300], (d) => 1000.0 + d)),
        isNotNull,
      );
    });

    test('needs the entries to span 90 days', () {
      expect(projectNetWorth(_at([0, 30, 60, 89], (d) => 1000.0)), isNull);
      expect(projectNetWorth(_at([0, 30, 60, 90], (d) => 1000.0)), isNotNull);
    });

    test('entries on one day have no trend', () {
      final same = [
        for (var i = 0; i < 5; i++) (date: DateTime(2026, 3, 1), net: i * 1.0),
      ];
      expect(projectNetWorth(same), isNull);
    });

    test('follows a steady rise and goes as far ahead as it looks back', () {
      // +300 every 30 days: 10 a day.
      final p = projectNetWorth(
        _at([0, 30, 60, 90, 120, 150], (d) => 1000.0 + 10 * d),
      )!;
      expect(p.entries, 6);
      expect(p.days, 150);
      expect(p.perDay, closeTo(10, 1e-9));
      expect(p.perMonth, closeTo(304.375, 1e-6));
      expect(p.from, DateTime(2026, 5, 31));
      expect(p.start, 2500);
      expect(p.to, DateTime(2026, 10, 28));
      expect(p.value, closeTo(4000, 1e-6));
    });

    test('counts irregular gaps by date, not by entry', () {
      // Two a day, logged at very uneven gaps.
      final p = projectNetWorth(
        _at([0, 5, 6, 80, 200, 201], (d) => 500.0 + 2 * d),
      )!;
      expect(p.perDay, closeTo(2, 1e-9));
      expect(p.value, closeTo(500 + 2 * 201 + 2 * 201, 1e-6));
    });

    test('fits the best line, not one through the ends', () {
      // Up and down: the ends alone would say 10 every 90 days, but the
      // best fit is 300 / 4500 a day.
      final p = projectNetWorth(
        _at([0, 30, 60, 90], (d) => [0.0, 10.0, 0.0, 10.0][d ~/ 30]),
      )!;
      expect(p.perDay, closeTo(1 / 15, 1e-12));
      expect(p.value, closeTo(10 + 90 / 15, 1e-9));
    });

    test('goes at most a year ahead', () {
      final p = projectNetWorth(_at([0, 365, 730, 1095], (d) => 1000.0 + d))!;
      expect(p.days, 1095);
      expect(p.to, DateTime(2026, 1, 1 + 1095 + 365));
      expect(p.value, closeTo(1000 + 1095 + 365, 1e-6));
    });

    test('works below zero and can cross it', () {
      // Paying down a debt: from −10,000, 50 better a day.
      final p = projectNetWorth(
        _at([0, 60, 120, 180], (d) => -10000.0 + 50 * d),
      )!;
      expect(p.start, -1000);
      expect(p.perDay, closeTo(50, 1e-9));
      expect(p.value, closeTo(8000, 1e-6));

      // Sliding further into debt.
      final down = projectNetWorth(
        _at([0, 60, 120, 180], (d) => -1000.0 - 5 * d),
      )!;
      expect(down.perDay, closeTo(-5, 1e-9));
      expect(down.value, closeTo(-1000 - 5 * 360, 1e-6));
    });

    test('a level history projects level', () {
      final p = projectNetWorth(_at([0, 40, 80, 120], (d) => 7777.0))!;
      expect(p.perDay, 0);
      expect(p.value, 7777);
    });

    test('ignores the time of day and changes of clocks', () {
      final p = projectNetWorth([
        (date: DateTime(2026, 3, 1, 23, 59), net: 0),
        (date: DateTime(2026, 3, 31, 0, 1), net: 30),
        (date: DateTime(2026, 4, 30, 12), net: 60),
        (date: DateTime(2026, 5, 30, 6), net: 90),
      ])!;
      expect(p.days, 90);
      expect(p.perDay, closeTo(1, 1e-9));
      expect(p.to, DateTime(2026, 8, 28));
    });

    test('gives up on amounts too large to work with', () {
      expect(
        projectNetWorth(_at([0, 30, 60, 90], (d) => d.isEven ? 1e308 : -1e308)),
        isNull,
      );
      expect(projectNetWorth(_at([0, 30, 60, 90], (d) => double.nan)), isNull);
    });
  });

  test('roughly keeps three significant figures', () {
    expect(roughly(3647053), 3650000);
    expect(roughly(-3647053), -3650000);
    expect(roughly(154457), 154000);
    expect(roughly(304.375), 304);
    expect(roughly(0.4), closeTo(0.4, 1e-12));
    expect(roughly(0), 0);
    expect(roughly(999.6), 1000);
    expect(roughly(double.infinity), double.infinity);
  });

  test('describeDays', () {
    expect(describeDays(1), '1 day');
    expect(describeDays(45), '45 days');
    expect(describeDays(90), '3 months');
    expect(describeDays(183), '6 months');
    expect(describeDays(365), '12 months');
    expect(describeDays(730), '2 years');
    expect(describeDays(913), '2.5 years');
  });
}
