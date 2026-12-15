// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:worthly/src/rates.dart';

import 'mocks.dart';

void main() {
  setUpAll(registerFallbacks);

  late MockHttpClient client;
  late RateSource source;
  final today = DateTime(2026, 12, 14);

  setUp(() {
    client = MockHttpClient();
    source = RateSource(client: client);
  });

  void answer(Future<http.Response> Function() body) =>
      when(() => client.get(any())).thenAnswer((_) => body());

  Matcher rateError(String text) =>
      throwsA(isA<RateException>().having((e) => e.message, 'message', text));

  test('sends only the date and the currency code', () async {
    answer(
      () async => http.Response(
        '{"base":"INR","date":"2026-06-05","rates":{"USD":0.0108}}',
        200,
      ),
    );
    await source.fetch(DateTime(2026, 6, 5), 'INR', today: today);

    final uri = verify(() => client.get(captureAny())).captured.single as Uri;
    expect(
      uri.toString(),
      'https://api.frankfurter.dev/v1/2026-06-05?base=INR',
    );
    verifyNoMoreInteractions(client);
  });

  test('no network becomes a RateException', () {
    when(() => client.get(any()))
        .thenThrow(const SocketException('Network is unreachable'));
    expect(
      source.fetch(DateTime(2026, 1, 1), 'USD', today: today),
      rateError('Could not fetch rates.'),
    );
  });

  test('a timeout becomes a RateException', () {
    answer(() => Future.error(TimeoutException('slow')));
    expect(
      source.fetch(DateTime(2026, 1, 1), 'USD', today: today),
      rateError('Could not fetch rates.'),
    );
  });

  test('a server error names its status code', () {
    answer(() async => http.Response('Service Unavailable', 503));
    expect(
      source.fetch(DateTime(2026, 1, 1), 'USD', today: today),
      rateError('Could not fetch rates (error 503).'),
    );
  });

  test('an unexpected answer becomes a RateException', () {
    for (final body in ['', '[]', '{"rates":[]}', '{"rates":{"EUR":"x"}}']) {
      answer(() async => http.Response(body, 200));
      expect(
        source.fetch(DateTime(2026, 1, 1), 'USD', today: today),
        rateError('The rate source sent something unexpected.'),
        reason: body,
      );
    }
  });

  test('closing the source closes its client', () {
    source.close();
    verify(() => client.close()).called(1);
  });
}
