// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/currencies.dart';

void main() {
  group('currencyNameInSentence', () {
    test('starts an ordinary word with a small letter', () {
      expect(currencyNameInSentence('EUR'), 'euro');
    });

    test('keeps the capitals of names led by a country or a people', () {
      expect(currencyNameInSentence('USD'), 'US dollar');
      expect(currencyNameInSentence('INR'), 'Indian rupee');
      expect(currencyNameInSentence('GBP'), 'British pound');
      expect(currencyNameInSentence('HKD'), 'Hong Kong dollar');
    });

    test('keeps a code the app has no name for as it is', () {
      expect(currencyNameInSentence('XAU'), 'XAU');
    });

    test(
      'no listed currency reads with a lower-case letter before a capital',
      () {
        for (final c in currencies) {
          final n = currencyNameInSentence(c.code);
          expect(
            RegExp(r'\b[a-z][A-Z]').hasMatch(n),
            isFalse,
            reason: '${c.code} reads as "$n"',
          );
        }
      },
    );
  });
}
