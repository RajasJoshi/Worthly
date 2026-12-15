// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';

import 'fuzz.dart';

void main() {
  final answer = utf8.encode(
    jsonEncode({
      'amount': 1.0,
      'base': 'USD',
      'date': '2026-12-11',
      'rates': {'EUR': 0.925926, 'INR': 92.0, 'GBP': 0.8, 'JPY': 151.23},
    }),
  );

  fuzz<List<int>>(
    'rates: any answer gives usable rates or a RateException',
    generate: (r) => Mutator(r).mutate(answer, maxSteps: 4),
    encode: (b) => b,
    check: (b) async {
      final rates = await onlyThrows<RateException, Rates>(
        () => parseFrankfurter(utf8.decode(b, allowMalformed: true), 'USD'),
      );
      if (rates == null) return;
      for (final v in rates.values.values) {
        if (!v.isFinite || v <= 0) throw StateError('Stored rate $v');
      }
      jsonEncode(rates.toJson());
    },
  );
}
