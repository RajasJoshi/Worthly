// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Exchange rates from Frankfurter (https://frankfurter.dev), which
/// publishes the European Central Bank's reference rates. It sends a date
/// and a currency code. Live prices for items, which are separate and
/// optional, are in `live_prices.dart`.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'model.dart';

class RateException implements Exception {
  const RateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class RateSource {
  RateSource({http.Client? client, this.baseUrl = defaultUrl})
    : _client = client ?? http.Client();

  static const defaultUrl = 'https://api.frankfurter.dev/v1';

  final http.Client _client;
  final String baseUrl;

  /// Rates for [date] with [base] as the base currency. For today or a
  /// later date it asks for the latest rates. On a weekend or holiday the
  /// source returns the last working day before it.
  Future<Rates> fetch(DateTime date, String base, {DateTime? today}) async {
    final now = dateOnly(today ?? DateTime.now());
    final day = dateOnly(date);
    final path = day.isBefore(now) ? formatIsoDate(day) : 'latest';
    final uri = Uri.parse('$baseUrl/$path')
        .replace(queryParameters: {'base': base});
    final http.Response res;
    try {
      res = await _client.get(uri).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const RateException('Could not fetch rates.');
    }
    if (res.statusCode != 200) {
      throw RateException('Could not fetch rates (error ${res.statusCode}).');
    }
    return parseFrankfurter(res.body, base);
  }

  void close() => _client.close();
}

/// Turns a Frankfurter answer, which gives units of each currency per one
/// unit of the base, into [Rates], which keep the value of one unit of each
/// currency in the base.
Rates parseFrankfurter(String body, String base) {
  try {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final rates = json['rates'] as Map<String, dynamic>;
    final values = <String, double>{base: 1};
    rates.forEach((code, v) {
      final r = (v as num).toDouble();
      final unit = 1 / r;
      // Skip rates that are zero, negative or out of a double's range:
      // they would give an infinite value that cannot be saved, or a value
      // of zero that hides an item from the totals.
      if (r > 0 && unit.isFinite && unit > 0) values[code] = unit;
    });
    return Rates(
      base: base,
      values: values,
      publishedOn: DateTime.parse(json['date'] as String),
    );
  } catch (_) {
    throw const RateException('The rate source sent something unexpected.');
  }
}
