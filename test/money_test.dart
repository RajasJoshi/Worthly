// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:worthly/src/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatMoney', () {
    test('groups rupees the Indian way when asked', () {
      expect(formatTotal(250000, 'INR'), '₹2,50,000');
      expect(formatTotal(12345678, 'INR'), '₹1,23,45,678');
      expect(formatTotal(250000, 'INR', indian: false), '₹250,000');
    });

    test('groups other currencies in threes', () {
      expect(formatTotal(1234567, 'USD'), r'$1,234,567');
      expect(formatTotal(1234567, 'EUR'), '€1,234,567');
    });

    test('uses the code when there is no symbol', () {
      expect(formatMoney(1200.5, 'CHF'), 'CHF 1,200.50');
    });

    test('drops whole decimals unless fixed', () {
      expect(formatMoney(12, 'USD'), r'$12');
      expect(formatMoney(12, 'USD', fixed: true), r'$12.00');
    });

    test('signs', () {
      expect(formatTotal(-1500, 'USD'), '−\$1,500');
      expect(formatTotal(1500, 'USD', signed: true), '+\$1,500');
      expect(formatTotal(0.2, 'USD', signed: true), r'$0');
    });

    test('yen has no decimals', () {
      expect(formatMoney(1500.4, 'JPY'), '¥1,500');
    });
  });

  group('parseAmount', () {
    test('reads common forms', () {
      expect(parseAmount('1,234.50'), 1234.5);
      expect(parseAmount('₹2,50,000'), 250000);
      expect(parseAmount(r'$ 6000'), 6000);
      expect(parseAmount('(500)'), -500);
      expect(parseAmount('−42'), -42);
      expect(parseAmount('1.234,56'), 1234.56);
      expect(parseAmount('12,5'), 12.5);
      expect(parseAmount('12,500'), 12500);
    });

    test('returns null without a number', () {
      expect(parseAmount(''), isNull);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount(null), isNull);
    });
  });

  group('parseDate', () {
    test('ISO, day-first, words and spreadsheet serials', () {
      expect(parseDate('2026-12-01'), DateTime(2026, 12, 1));
      expect(parseDate('01/12/2026'), DateTime(2026, 12, 1));
      expect(parseDate('12/31/2026'), DateTime(2026, 12, 31));
      expect(parseDate('1 Dec 2026'), DateTime(2026, 12, 1));
      expect(parseDate('Dec 1, 2026'), DateTime(2026, 12, 1));
      expect(parseDate('46357'), DateTime(2026, 12, 1));
    });

    test('rejects impossible dates', () {
      expect(parseDate('2026-02-31'), isNull);
      expect(parseDate('hello'), isNull);
      expect(parseDate('12'), isNull);
    });
  });

  group('formatPercent', () {
    test('one decimal under 100%, signed', () {
      expect(formatPercent(8.46), '+8.5%');
      expect(formatPercent(-3.846), '−3.8%');
      expect(formatPercent(99.94), '+99.9%');
    });

    test('whole numbers from 100%, grouped', () {
      expect(formatPercent(99.96), '+100%');
      expect(formatPercent(-100), '−100%');
      expect(formatPercent(1250.4), '+1,250%');
    });

    test('nothing shows as 0.0% with no sign', () {
      expect(formatPercent(0), '0.0%');
      expect(formatPercent(0.04), '0.0%');
      expect(formatPercent(-0.04), '0.0%');
    });

    test('huge and odd values stay short', () {
      expect(formatPercent(2e6), 'over +999,999%');
      expect(formatPercent(double.negativeInfinity), 'over −999,999%');
      expect(formatPercent(double.nan), '–');
    });
  });

  test('formatDate', () {
    expect(formatDate(DateTime(2026, 12, 1)), '1 Dec 2026');
  });
}
