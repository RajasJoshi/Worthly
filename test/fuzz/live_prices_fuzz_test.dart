// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/live_prices.dart';
import 'package:worthly/src/model.dart';

import '../price_fakes.dart';
import 'fuzz.dart';

void main() {
  final market = utf8.encode(
    jsonEncode({
      'date': '2026-12-26',
      'inr': {
        'xau': 0.0000029,
        'xag': 0.00025,
        'btc': 0.00000022,
        'usd': 0.0108,
      },
    }),
  );
  final quote = utf8.encode(
    jsonEncode({
      'Global Quote': {
        '01. symbol': 'IBM',
        '05. price': '182.5000',
        '07. latest trading day': '2026-12-11',
      },
    }),
  );
  final link = utf8.encode(
    jsonEncode(const PriceLink.metal('xau', purity: 0.916).toJson()),
  );

  void usable(double p) {
    if (!p.isFinite || p <= 0) throw StateError('Price $p');
  }

  fuzz<List<int>>(
    'live prices: any market file gives usable prices or a PriceException',
    generate: (r) => Mutator(r).mutate(market, maxSteps: 4),
    encode: (b) => b,
    check: (b) async {
      final m = await onlyThrows<PriceException, MarketPrices>(
        () => parseMarketFile(utf8.decode(b, allowMalformed: true), 'INR'),
      );
      m?.prices.values.forEach(usable);
    },
  );

  fuzz<List<int>>(
    'live prices: any NAV file gives usable NAVs or a PriceException',
    generate: (r) => Mutator(r).mutate(utf8.encode(amfiSample), maxSteps: 6),
    encode: (b) => b,
    check: (b) async {
      final navs = await onlyThrows<PriceException, Map<String, Nav>>(
        () => parseAmfi(utf8.decode(b, allowMalformed: true)),
      );
      for (final n in navs?.values ?? const <Nav>[]) {
        usable(n.value);
      }
    },
  );

  fuzz<List<int>>(
    'live prices: any quote gives a usable price or a PriceException',
    generate: (r) => Mutator(r).mutate(quote, maxSteps: 4),
    encode: (b) => b,
    check: (b) async {
      final q = await onlyThrows<PriceException, StockQuote>(
        () => parseGlobalQuote(utf8.decode(b, allowMalformed: true)),
      );
      if (q != null) usable(q.price);
    },
  );

  fuzz<List<int>>(
    'live prices: any stored link reads as a safe link or none',
    generate: (r) => Mutator(r).mutate(link, maxSteps: 4),
    encode: (b) => b,
    check: (b) async {
      Object? j;
      try {
        j = jsonDecode(utf8.decode(b, allowMalformed: true));
      } on FormatException {
        return;
      }
      final l = PriceLink.fromJson(j);
      if (l == null) return;
      if (normalSymbol(l.feed, l.symbol) != l.symbol) {
        throw StateError('Unsafe symbol ${l.symbol}');
      }
      if (!(l.purity > 0 && l.purity <= 1)) throw StateError('Purity');
      if (PriceLink.fromJson(l.toJson()) != l) throw StateError('Round trip');
      l.fits(QuantityUnit.gram, 'INR');
    },
  );
}
