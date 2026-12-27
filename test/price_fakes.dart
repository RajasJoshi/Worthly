// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// A fake of the three live price sources, answering from fixed tables.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:worthly/src/live_prices.dart';

/// US dollars for one unit of each code: a troy ounce of gold or silver,
/// one coin, one unit of a currency.
const usdPrices = {
  'usd': 1.0,
  'inr': 1 / 92,
  'eur': 1.08,
  'gbp': 1.25,
  'xau': 3632.0,
  'xag': 42.5,
  'btc': 49000.0,
};

/// Part of AMFI's file, as it is laid out.
const amfiSample = '''
Scheme Code;ISIN Div Payout/ ISIN Growth;ISIN Div Reinvestment;Scheme Name;Plan;Option;Net Asset Value;Date

Open Ended Schemes(Children’s Fund - Childrens' Fund)

Axis Mutual Fund

135762;INF846K01WO1;-;Axis Children's Fund;Direct Plan;Growth Option;31.4089;13-Dec-2026
135765;INF846K01WP8;-;Axis Children's Fund;Direct Plan;IDCW Option;28.9332;13-Dec-2026
120503;INF209K01YY2;-;Some Equity Fund - Direct Growth;Direct Plan;Growth Option;102.5;13-Dec-2026
''';

/// Answers price requests and lists the addresses asked for in [log].
/// [failMarket] makes the exchange-api addresses fail; [missing] lists
/// days with no file (404), as `YYYY-MM-DD`.
http.Client fakePriceClient({
  List<Uri>? log,
  bool failMarket = false,
  bool failAll = false,
  Set<String> missing = const {},
  Set<String> failHosts = const {},
  String? alphaVantageBody,
}) => MockClient((req) async {
  log?.add(req.url);
  if (failAll || failHosts.contains(req.url.host)) throw Exception('offline');
  final url = req.url;
  if (url.host == 'portal.amfiindia.com') {
    return http.Response.bytes(utf8.encode(amfiSample), 200);
  }
  if (url.host == 'www.alphavantage.co') {
    return http.Response(
      alphaVantageBody ??
          jsonEncode({
            'Global Quote': {
              '01. symbol': url.queryParameters['symbol'],
              '05. price': '2450.0000',
              '07. latest trading day': '2026-12-11',
            },
          }),
      200,
    );
  }
  if (failMarket) throw Exception('offline');
  // .../currency-api@2026-12-14/v1/currencies/inr.min.json or
  // https://2026-12-14.currency-api.pages.dev/v1/currencies/inr.min.json
  final m = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(url.toString());
  final day = m!.group(1)!;
  if (missing.contains(day)) return http.Response('Not found', 404);
  final code = url.pathSegments.last.split('.').first;
  final base = usdPrices[code]!;
  return http.Response(
    jsonEncode({
      'date': day,
      code: {
        for (final e in usdPrices.entries)
          if (e.key != code) e.key: base / e.value,
      },
    }),
    200,
  );
});

PriceSource fakePrices({
  List<Uri>? log,
  bool failMarket = false,
  bool failAll = false,
  Set<String> missing = const {},
  Set<String> failHosts = const {},
  String? alphaVantageBody,
}) => PriceSource(
  client: fakePriceClient(
    log: log,
    failMarket: failMarket,
    failAll: failAll,
    missing: missing,
    failHosts: failHosts,
    alphaVantageBody: alphaVantageBody,
  ),
);
