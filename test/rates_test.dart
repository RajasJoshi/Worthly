// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:worthly/src/rates.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('asks for a past date, inverts the rates and keeps the base', () async {
    final log = <Uri>[];
    final src = RateSource(client: fakeRates(log: log));
    final r = await src.fetch(
      DateTime(2026, 6, 5),
      'USD',
      today: DateTime(2026, 12, 14),
    );
    expect(log.single.path, '/v1/2026-06-05');
    expect(log.single.queryParameters, {'base': 'USD'});
    expect(r.base, 'USD');
    expect(r.unit('INR'), closeTo(1 / 92, 1e-12));
    expect(r.price('EUR', 'USD'), closeTo(1.08, 1e-5));
    expect(r.publishedOn, DateTime(2026, 6, 5));
  });

  test('today and later use the latest rates', () async {
    final log = <Uri>[];
    final src = RateSource(client: fakeRates(log: log));
    await src.fetch(
      DateTime(2026, 12, 14),
      'INR',
      today: DateTime(2026, 12, 14),
    );
    expect(log.single.path, '/v1/latest');
  });

  test('network failure becomes a RateException', () async {
    final src = RateSource(client: fakeRates(fail: true));
    expect(
      src.fetch(DateTime(2026, 1, 1), 'USD'),
      throwsA(isA<RateException>()),
    );
  });

  test('bad answers become a RateException', () {
    expect(
      () => parseFrankfurter('not json', 'USD'),
      throwsA(isA<RateException>()),
    );
  });
}
