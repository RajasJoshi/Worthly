// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Live prices for items entered as a weight or a count: gold and silver,
/// coins, Indian mutual funds, and shares or ETFs. An item is linked to a
/// price once; each new entry can then fetch today's price instead of the
/// user typing it. Typing a price always works, and nothing here is needed
/// to use the app offline.
///
/// Three sources are used, each only when an item is linked to it:
///
/// - Gold, silver and coins come from the free exchange-api
///   (https://github.com/fawazahmed0/exchange-api), one file per currency
///   and day. The request names only the currency and the date, the same
///   for everyone who holds anything in that currency.
/// - Indian mutual fund NAVs come from AMFI's daily file of every scheme
///   (https://www.amfiindia.com). The request is the same for everyone.
/// - Shares and ETFs come from Alpha Vantage
///   (https://www.alphavantage.co), with the user's own free key. Each
///   request names one symbol, so it shows Alpha Vantage what is held,
///   though never how much.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'dart:io';

import 'model.dart';
import 'owner_only.dart';

export 'price_link.dart';

class PriceException implements Exception {
  const PriceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One day's prices of gold, silver and coins in one currency: the price
/// of one unit of each code (a troy ounce of metal, one coin) in
/// [currency].
class MarketPrices {
  const MarketPrices({
    required this.currency,
    required this.date,
    required this.prices,
  });

  final String currency;

  /// The day the file is for.
  final DateTime date;
  final Map<String, double> prices;

  double? operator [](String code) => prices[code];
}

/// Reads an exchange-api file such as `currencies/inr.json`, which gives
/// how many of each code one unit of the currency buys.
MarketPrices parseMarketFile(String body, String currency) {
  try {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final date = DateTime.parse(json['date'] as String);
    final table = json[currency.toLowerCase()] as Map<String, dynamic>;
    final prices = <String, double>{};
    table.forEach((code, v) {
      if (v is! num) return;
      final per = v.toDouble();
      final price = 1 / per;
      if (per > 0 && price.isFinite && price > 0) prices[code] = price;
    });
    return MarketPrices(
      currency: currency,
      date: dateOnly(date),
      prices: prices,
    );
  } catch (_) {
    throw const PriceException('The price source sent something unexpected.');
  }
}

/// A fund's NAV on [date].
class Nav {
  const Nav(this.value, this.date, this.name);
  final double value;
  final DateTime date;
  final String name;
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// Reads AMFI's NAVAll.txt: lines of `code;isin;isin;name;nav;date` or
/// `code;isin;isin;name;plan;option;nav;date`, with headings and blank
/// lines between fund houses. Lines that don't fit are skipped.
Map<String, Nav> parseAmfi(String body) {
  final out = <String, Nav>{};
  for (final line in const LineSplitter().convert(body)) {
    final f = line.split(';');
    if (f.length < 6) continue;
    final code = f.first.trim();
    if (!RegExp(r'^[0-9]{3,8}$').hasMatch(code)) continue;
    final nav = double.tryParse(f[f.length - 2].trim());
    final date = _amfiDate(f.last.trim());
    if (nav == null || !nav.isFinite || nav <= 0 || date == null) continue;
    out[code] = Nav(nav, date, f[3].trim());
  }
  if (out.isEmpty) {
    throw const PriceException('The NAV file had no funds in it.');
  }
  return out;
}

/// 24-Dec-2026.
DateTime? _amfiDate(String s) {
  final p = s.split('-');
  if (p.length != 3) return null;
  final d = int.tryParse(p[0]);
  final m = _months[p[1].toLowerCase()];
  final y = int.tryParse(p[2]);
  if (d == null || m == null || y == null || d < 1 || d > 31) return null;
  return DateTime(y, m, d);
}

/// A share's latest close.
class StockQuote {
  const StockQuote(this.price, this.date);
  final double price;
  final DateTime? date;
}

/// Reads Alpha Vantage's GLOBAL_QUOTE answer. Its own messages, such as
/// the daily limit or a wrong key, come back as the error.
StockQuote parseGlobalQuote(String body) {
  Map<String, dynamic> json;
  try {
    json = jsonDecode(body) as Map<String, dynamic>;
  } catch (_) {
    throw const PriceException('Alpha Vantage sent something unexpected.');
  }
  final q = json['Global Quote'];
  if (q is Map && q.isNotEmpty) {
    final price = double.tryParse('${q['05. price']}');
    final date = DateTime.tryParse('${q['07. latest trading day']}');
    if (price != null && price.isFinite && price > 0) {
      return StockQuote(price, date == null ? null : dateOnly(date));
    }
  }
  if (q is Map) {
    throw const PriceException('Alpha Vantage doesn’t know this symbol.');
  }
  for (final k in const ['Information', 'Note', 'Error Message']) {
    if (json[k] != null) {
      throw PriceException(
        k == 'Error Message' ? 'Alpha Vantage doesn’t know this symbol.' : 'Alpha Vantage refused: it allows 25 requests a day with a free key, or the key is wrong.',
      );
    }
  }
  throw const PriceException('Alpha Vantage sent something unexpected.');
}

/// Fetches prices. Every request carries no cookies and nothing about the
/// user beyond what each source's docs above say.
class PriceSource {
  PriceSource({
    http.Client? client,
    this.marketUrls = defaultMarketUrls,
    this.amfiUrl = defaultAmfiUrl,
    this.alphaVantageUrl = defaultAlphaVantageUrl,
  }) : _client = client ?? http.Client();

  /// Where the day's file is, `{date}` being `YYYY-MM-DD` and `{code}` the
  /// currency in lower case. The second is the project's own mirror, used
  /// when the first fails.
  static const defaultMarketUrls = [
    'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@{date}/v1/currencies/{code}.min.json',
    'https://{date}.currency-api.pages.dev/v1/currencies/{code}.min.json',
  ];
  static const defaultAmfiUrl =
      'https://portal.amfiindia.com/spages/NAVAll.txt';
  static const defaultAlphaVantageUrl = 'https://www.alphavantage.co/query';

  final http.Client _client;
  final List<String> marketUrls;
  final String amfiUrl;
  final String alphaVantageUrl;

  static const _timeout = Duration(seconds: 20);

  Future<http.Response?> _get(Uri uri) async {
    try {
      return await _client.get(uri).timeout(_timeout);
    } catch (_) {
      return null;
    }
  }

  /// Gold, silver and coin prices in [currency] for [date]. The file for a
  /// day is published during that day, and a day can be missing, so the
  /// two days before are tried too; the answer says which day it is for.
  Future<MarketPrices> market(String currency, DateTime date) async {
    final code = currency.toLowerCase();
    if (!RegExp(r'^[a-z]{3}$').hasMatch(code)) {
      throw const PriceException('No prices for this currency.');
    }
    var reached = false;
    for (var back = 0; back < 3; back++) {
      final day = formatIsoDate(dateOnly(date).subtract(Duration(days: back)));
      for (final pattern in marketUrls) {
        final uri = Uri.parse(
          pattern.replaceAll('{date}', day).replaceAll('{code}', code),
        );
        final res = await _get(uri);
        if (res == null) continue;
        reached = true;
        if (res.statusCode == 200) return parseMarketFile(res.body, currency);
      }
      if (!reached) break;
    }
    throw PriceException(
      reached
          ? 'No prices were published for ${formatIsoDate(date)}.'
          : 'Could not fetch prices.',
    );
  }

  /// Every Indian mutual fund's latest NAV, by scheme code.
  Future<Map<String, Nav>> amfi() async {
    final res = await _get(Uri.parse(amfiUrl));
    if (res == null) throw const PriceException('Could not fetch NAVs.');
    if (res.statusCode != 200) {
      throw PriceException('Could not fetch NAVs (error ${res.statusCode}).');
    }
    return parseAmfi(res.body);
  }

  /// The latest close of [symbol] on Alpha Vantage.
  Future<StockQuote> stock(String symbol, String key) async {
    final uri = Uri.parse(alphaVantageUrl).replace(
      queryParameters: {
        'function': 'GLOBAL_QUOTE',
        'symbol': symbol,
        'apikey': key,
      },
    );
    final res = await _get(uri);
    if (res == null) {
      throw const PriceException('Could not reach Alpha Vantage.');
    }
    if (res.statusCode != 200) {
      throw PriceException(
        'Could not fetch the price (error ${res.statusCode}).',
      );
    }
    return parseGlobalQuote(res.body);
  }

  void close() => _client.close();
}

/// One item to price: its link, the unit its quantity is in and its
/// currency.
class PriceRequest {
  const PriceRequest(this.link, this.unit, this.currency);
  final PriceLink link;
  final QuantityUnit unit;
  final String currency;
}

/// The price of one unit of a request's quantity, or why there is none.
class PriceResult {
  const PriceResult.found(double this.price, this.on, this.source)
    : problem = null;
  const PriceResult.failed(String this.problem)
    : price = null,
      on = null,
      source = null;

  final double? price;

  /// The day the price is for.
  final DateTime? on;

  /// Such as "exchange-api" or "AMFI".
  final String? source;
  final String? problem;

  bool get ok => price != null;
}

/// The price of one [unit] of a metal whose pure troy ounce costs
/// [ounce], at [purity], with [premium] percent added.
double metalPrice(
  double ounce,
  QuantityUnit unit, {
  required double purity,
  double? unitGrams,
  double premium = 0,
}) {
  final grams = unit == QuantityUnit.unit ? unitGrams! : unit.grams!;
  return ounce / gramsPerTroyOunce * grams * purity * (1 + premium / 100);
}

/// Rounds a fetched price so it reads well in a field: whole cents for
/// most prices, more places for small ones such as a cheap coin.
double tidyPrice(double p) {
  final places = p >= 1 ? 2 : (p >= 0.01 ? 4 : 8);
  return double.parse(p.toStringAsFixed(places));
}

/// Prices every request for an entry dated [date]. Each source is asked
/// once: one file per currency for metals and coins, one NAV file, and
/// one request per share symbol. Funds and shares have only their latest
/// close, so for an entry dated before [today] they are left to the user.
/// A failure prices nothing for that source and is given as each item's
/// problem; other items still get their price.
Future<List<PriceResult>> priceAll(
  PriceSource source,
  List<PriceRequest> requests, {
  required DateTime date,
  required DateTime today,
  MetalPremiums premiums = const MetalPremiums(),
  String? alphaVantageKey,
}) async {
  final day = dateOnly(date);
  final latestOnly = day.isBefore(dateOnly(today));
  final markets = <String, Future<MarketPrices>>{};
  Future<Map<String, Nav>>? navs;
  final stocks = <String, Future<StockQuote>>{};

  Future<PriceResult> one(PriceRequest r) async {
    final link = r.link;
    if (!link.fits(r.unit, r.currency)) {
      return PriceResult.failed(
        link.feed == PriceFeed.amfi && r.currency != 'INR'
            ? 'AMFI NAVs are in rupees. Set the item’s currency to INR.'
            : 'This price doesn’t fit how the item is entered.',
      );
    }
    try {
      switch (link.feed) {
        case PriceFeed.market:
          final m = await markets.putIfAbsent(
            r.currency,
            () => source.market(r.currency, day),
          );
          final p = m[link.symbol];
          if (p == null) {
            return PriceResult.failed(
              'No price for ${link.symbol.toUpperCase()} in ${r.currency}.',
            );
          }
          final price = link.isMetal
              ? metalPrice(
                  p,
                  r.unit,
                  purity: link.purity,
                  unitGrams: link.unitGrams,
                  premium: premiums.of(r.currency, link.symbol),
                )
              : p;
          return PriceResult.found(tidyPrice(price), m.date, 'exchange-api');
        case PriceFeed.amfi:
          if (latestOnly) {
            return const PriceResult.failed(
              'AMFI has only the latest NAV, so type the price for an earlier date.',
            );
          }
          final all = await (navs ??= source.amfi());
          final nav = all[link.symbol];
          if (nav == null) {
            return PriceResult.failed(
              'No fund with scheme code ${link.symbol}.',
            );
          }
          return PriceResult.found(nav.value, nav.date, 'AMFI');
        case PriceFeed.alphaVantage:
          if (latestOnly) {
            return const PriceResult.failed(
              'Alpha Vantage gives only the latest close, so type the price for an earlier date.',
            );
          }
          final key = alphaVantageKey?.trim() ?? '';
          if (key.isEmpty) {
            return const PriceResult.failed(
              'Add your Alpha Vantage key in Settings to fetch share prices.',
            );
          }
          final q = await stocks.putIfAbsent(
            link.symbol,
            () => source.stock(link.symbol, key),
          );
          final p = link.pence ? q.price / 100 : q.price;
          return PriceResult.found(tidyPrice(p), q.date, 'Alpha Vantage');
      }
    } on PriceException catch (e) {
      return PriceResult.failed(e.message);
    }
  }

  // One at a time, so a source is asked once even for many items.
  final out = <PriceResult>[];
  for (final r in requests) {
    out.add(await one(r));
  }
  return out;
}

/// Keeps the Alpha Vantage key out of the data file and its backups.
abstract class PriceKeyStore {
  Future<String?> load();

  /// Saves [key], or deletes the saved one when null or empty.
  Future<void> save(String? key);
}

class MemoryPriceKeyStore implements PriceKeyStore {
  MemoryPriceKeyStore([this.key]);
  String? key;

  @override
  Future<String?> load() async => key;

  @override
  Future<void> save(String? key) async =>
      this.key = (key == null || key.trim().isEmpty) ? null : key.trim();
}

/// The key in an owner-only file in the app's own folder, beside the data
/// file but not in it.
class FilePriceKeyStore implements PriceKeyStore {
  FilePriceKeyStore(this.directory);
  final Directory directory;

  File get file => File('${directory.path}/price-keys.json');

  @override
  Future<String?> load() async {
    try {
      final f = file;
      if (!await f.exists()) return null;
      restrictToOwner(f.path);
      final j = jsonDecode(await f.readAsString());
      final k = j is Map ? j['alphaVantage'] : null;
      return k is String && k.trim().isNotEmpty ? k.trim() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String? key) async {
    final f = file;
    final k = key?.trim() ?? '';
    if (k.isEmpty) {
      if (await f.exists()) await f.delete();
      return;
    }
    await directory.create(recursive: true);
    restrictToOwner(directory.path, folder: true);
    final tmp = File('${f.path}.tmp');
    await tmp.create();
    restrictToOwner(tmp.path);
    await tmp.writeAsString(jsonEncode({'alphaVantage': k}), flush: true);
    await tmp.rename(f.path);
  }
}
