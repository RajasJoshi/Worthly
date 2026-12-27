// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// What an item's live price is linked to, and the regional premium on
/// gold and silver. Stored with each item; the sources themselves are in
/// `live_prices.dart`.
library;

import 'dart:convert';

import 'holding.dart';
import 'money.dart';

/// Where a live price comes from. To add one, add it at the end; never
/// change an existing id.
enum PriceFeed {
  /// Gold, silver and coins, from exchange-api.
  market('market'),

  /// An Indian mutual fund's NAV, from AMFI.
  amfi('amfi'),

  /// A share or ETF, from Alpha Vantage with the user's key.
  alphaVantage('alpha-vantage');

  const PriceFeed(this.id);

  /// Stored in files.
  final String id;

  static PriceFeed? fromId(Object? id) {
    for (final f in values) {
      if (f.id == id) return f;
    }
    return null;
  }
}

/// The metals with a live price, by their code in the price files. The
/// price is for one troy ounce of the pure metal.
const metalNames = {'xau': 'Gold', 'xag': 'Silver'};

/// Grams in a troy ounce, the unit metal prices are quoted in.
const gramsPerTroyOunce = 31.1034768;

/// Common coins, for suggestions and names. Any code in the price file
/// works, such as `ltc` or `xmr`.
const coinNames = {
  'btc': 'Bitcoin',
  'eth': 'Ethereum',
  'sol': 'Solana',
  'xrp': 'XRP',
  'bnb': 'BNB',
  'ada': 'Cardano',
  'doge': 'Dogecoin',
  'ltc': 'Litecoin',
  'dot': 'Polkadot',
  'usdt': 'Tether',
  'usdc': 'USD Coin',
};

/// How pure a metal is, as the share of pure metal in it.
class Fineness {
  const Fineness(this.value, this.label);
  final double value;

  /// Such as "22 carat (916)".
  final String label;
}

/// The usual purities of [metal], the first being the one new links start
/// with.
List<Fineness> finenessesOf(String metal) => switch (metal) {
  'xag' => const [
    Fineness(0.999, 'Fine silver (999)'),
    Fineness(0.925, 'Sterling silver (925)'),
    Fineness(0.900, 'Coin silver (900)'),
  ],
  _ => const [
    Fineness(0.999, '24 carat (999)'),
    Fineness(0.995, '24 carat bar (995)'),
    Fineness(0.916, '22 carat (916)'),
    Fineness(0.750, '18 carat (750)'),
    Fineness(0.585, '14 carat (585)'),
    Fineness(0.375, '9 carat (375)'),
  ],
};

/// What an item's price is linked to.
class PriceLink {
  const PriceLink({
    required this.feed,
    required this.symbol,
    this.purity = 1,
    this.unitGrams,
    this.pence = false,
  });

  /// Gold or silver of [purity], for an item weighed in grams, tolas or
  /// ounces, or counted in units of [unitGrams] each, such as sovereign
  /// gold bonds (1 gram each) or one-ounce coins.
  const PriceLink.metal(String metal, {this.purity = 0.999, this.unitGrams})
    : feed = PriceFeed.market,
      symbol = metal,
      pence = false;

  const PriceLink.coin(this.symbol)
    : feed = PriceFeed.market,
      purity = 1,
      unitGrams = null,
      pence = false;

  /// An Indian mutual fund by its AMFI scheme code, such as `120503`.
  const PriceLink.fund(this.symbol)
    : feed = PriceFeed.amfi,
      purity = 1,
      unitGrams = null,
      pence = false;

  /// A share or ETF by its Alpha Vantage symbol, such as `IBM`,
  /// `TSCO.LON` or `RELIANCE.BSE`. [pence] divides the quote by 100, for
  /// London prices quoted in pence.
  const PriceLink.stock(this.symbol, {this.pence = false})
    : feed = PriceFeed.alphaVantage,
      purity = 1,
      unitGrams = null;

  final PriceFeed feed;

  /// The metal or coin's code in lower case, the fund's scheme code, or
  /// the share's symbol in upper case.
  final String symbol;

  /// For metals, the share of pure metal, above 0 and at most 1.
  final double purity;

  /// For metals counted in units, the grams of metal in one unit.
  final double? unitGrams;

  /// For shares, true when the quote is in pence or cents.
  final bool pence;

  bool get isMetal =>
      feed == PriceFeed.market && metalNames.containsKey(symbol);

  bool get isCoin => feed == PriceFeed.market && !isMetal;

  /// Gold and silver are priced the same for any day; funds and shares
  /// only as of their latest close.
  bool get dated => feed == PriceFeed.market;

  /// Names the link, such as "Gold, 22 carat (916)", "Bitcoin (BTC)",
  /// "AMFI scheme 120503" or "TSCO.LON on Alpha Vantage".
  String get label {
    if (isMetal) {
      final name = metalNames[symbol]!;
      for (final f in finenessesOf(symbol)) {
        if (f.value == purity) return '$name, ${f.label}';
      }
      return '$name, ${formatPlain(purity * 1000)} fine';
    }
    return switch (feed) {
      PriceFeed.market => switch (coinNames[symbol]) {
        final n? => '$n (${symbol.toUpperCase()})',
        null => symbol.toUpperCase(),
      },
      PriceFeed.amfi => 'AMFI scheme $symbol',
      PriceFeed.alphaVantage => '$symbol on Alpha Vantage',
    };
  }

  /// Whether this link can price an item counted or weighed in [unit], in
  /// [currency]. AMFI NAVs are in rupees only.
  bool fits(QuantityUnit unit, String currency) => switch (feed) {
    PriceFeed.market =>
      isMetal
          ? unit.mode == AmountMode.weight ||
                (unit == QuantityUnit.unit && unitGrams != null)
          : unit == QuantityUnit.unit,
    PriceFeed.amfi => unit == QuantityUnit.unit && currency == 'INR',
    PriceFeed.alphaVantage => unit == QuantityUnit.unit,
  };

  Map<String, dynamic> toJson() => {
    'feed': feed.id,
    'symbol': symbol,
    if (isMetal) 'purity': purity,
    if (isMetal && unitGrams != null) 'unitGrams': unitGrams,
    if (pence) 'pence': true,
  };

  /// Null when [j] isn't a link as Worthly writes it, such as one to a
  /// source a newer version added. The item then keeps its typed price.
  static PriceLink? fromJson(Object? j) {
    if (j is! Map) return null;
    final feed = PriceFeed.fromId(j['feed']);
    final raw = j['symbol'];
    if (feed == null || raw is! String) return null;
    final symbol = normalSymbol(feed, raw);
    if (symbol == null) return null;
    if (feed == PriceFeed.market && metalNames.containsKey(symbol)) {
      final p = j['purity'];
      final g = j['unitGrams'];
      final purity = p is num ? p.toDouble() : 0.999;
      final grams = g is num ? g.toDouble() : null;
      if (!(purity > 0 && purity <= 1)) return null;
      if (grams != null && !(grams > 0 && grams.isFinite)) return null;
      return PriceLink.metal(symbol, purity: purity, unitGrams: grams);
    }
    return PriceLink(
      feed: feed,
      symbol: symbol,
      pence: feed == PriceFeed.alphaVantage && j['pence'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PriceLink &&
      other.feed == feed &&
      other.symbol == symbol &&
      other.purity == purity &&
      other.unitGrams == unitGrams &&
      other.pence == pence;

  @override
  int get hashCode => Object.hash(feed, symbol, purity, unitGrams, pence);
}

/// [raw] as [feed] stores it, or null when it can't be one: coins are
/// letters and digits in lower case, scheme codes are digits, and share
/// symbols are letters, digits, dots and dashes in upper case. Nothing
/// else can reach a web address.
String? normalSymbol(PriceFeed feed, String raw) {
  final s = raw.trim();
  final ok = switch (feed) {
    PriceFeed.market => RegExp(r'^[A-Za-z0-9]{2,12}$'),
    PriceFeed.amfi => RegExp(r'^[0-9]{3,8}$'),
    PriceFeed.alphaVantage => RegExp(r'^[A-Za-z0-9][A-Za-z0-9.\-]{0,19}$'),
  };
  if (!ok.hasMatch(s)) return null;
  return switch (feed) {
    PriceFeed.market => s.toLowerCase(),
    PriceFeed.amfi => s,
    PriceFeed.alphaVantage => s.toUpperCase(),
  };
}

/// The percentage added to the world price of [metal] for items priced in
/// [currency], unless the user set their own. In India, gold and silver
/// trade at about the world price plus import duty: 15% since 13 May 2026
/// (10% basic customs duty and a 5% cess). GST, paid when buying, is left
/// out, as it isn't part of what the metal is worth.
double defaultPremium(String currency, String metal) => switch (currency) {
  'INR' when metal == 'xau' || metal == 'xag' => 15,
  _ => 0,
};

/// The user's own premiums, by currency and then metal, such as
/// `{'INR': {'xau': 12}}`. Ones not set use [defaultPremium].
class MetalPremiums {
  const MetalPremiums([this.values = const {}]);

  final Map<String, Map<String, double>> values;

  double of(String currency, String metal) =>
      values[currency]?[metal] ?? defaultPremium(currency, metal);

  bool isSet(String currency, String metal) => values[currency]?[metal] != null;

  /// With [percent] for [metal] in [currency], or back to the usual one
  /// when null.
  MetalPremiums withValue(String currency, String metal, double? percent) {
    final next = {
      for (final e in values.entries) e.key: {...e.value},
    };
    final m = next.putIfAbsent(currency, () => {});
    if (percent == null) {
      m.remove(metal);
    } else {
      m[metal] = percent;
    }
    if (m.isEmpty) next.remove(currency);
    return MetalPremiums(next);
  }

  bool get isEmpty => values.isEmpty;

  Map<String, dynamic> toJson() => values;

  /// Skips anything that isn't a percentage from -50 to 100, so an odd
  /// value never stops the settings from being read.
  static MetalPremiums fromJson(Object? j) {
    if (j is! Map) return const MetalPremiums();
    final out = <String, Map<String, double>>{};
    j.forEach((cur, metals) {
      if (cur is! String || metals is! Map) return;
      metals.forEach((metal, v) {
        if (metal is! String || !metalNames.containsKey(metal)) return;
        if (v is! num) return;
        final d = v.toDouble();
        if (d < -50 || d > 100) return;
        out.putIfAbsent(cur, () => {})[metal] = d;
      });
    });
    return MetalPremiums(out);
  }

  @override
  bool operator ==(Object other) =>
      other is MetalPremiums && jsonEncode(other.values) == jsonEncode(values);

  @override
  int get hashCode => jsonEncode(values).hashCode;
}
