// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/live_prices.dart';
import 'package:worthly/src/model.dart';

import 'helpers.dart';
import 'price_fakes.dart';

const gold22 = PriceLink.metal('xau', purity: 0.916);
final today = DateTime(2026, 12, 14);

void main() {
  group('price links', () {
    test('round-trip through JSON', () {
      const links = [
        PriceLink.metal('xau'),
        gold22,
        PriceLink.metal('xau', unitGrams: 1),
        PriceLink.metal('xag', purity: 0.925),
        PriceLink.coin('btc'),
        PriceLink.fund('120503'),
        PriceLink.stock('TSCO.LON', pence: true),
        PriceLink.stock('IBM'),
      ];
      for (final l in links) {
        final back = PriceLink.fromJson(jsonDecode(jsonEncode(l.toJson())));
        expect(back, l, reason: l.label);
      }
    });

    test('odd or unsafe links are dropped, not guessed', () {
      for (final j in <Object?>[
        null,
        'xau',
        {'feed': 'market'},
        {'feed': 'newer-source', 'symbol': 'abc'},
        {'feed': 'market', 'symbol': '../etc'},
        {'feed': 'amfi', 'symbol': '12ab'},
        {'feed': 'alpha-vantage', 'symbol': 'IBM&apikey=x'},
        {'feed': 'market', 'symbol': 'xau', 'purity': 1.5},
        {'feed': 'market', 'symbol': 'xau', 'purity': 0},
        {'feed': 'market', 'symbol': 'xau', 'unitGrams': -1},
      ]) {
        expect(PriceLink.fromJson(j), isNull, reason: '$j');
      }
    });

    test('symbols are stored in one case', () {
      expect(normalSymbol(PriceFeed.market, ' BTC '), 'btc');
      expect(normalSymbol(PriceFeed.alphaVantage, 'tsco.lon'), 'TSCO.LON');
      expect(normalSymbol(PriceFeed.amfi, '120503'), '120503');
      expect(normalSymbol(PriceFeed.market, 'b/c'), isNull);
    });

    test('labels name what is linked', () {
      expect(gold22.label, 'Gold, 22 carat (916)');
      expect(const PriceLink.metal('xag').label, 'Silver, Fine silver (999)');
      expect(const PriceLink.coin('btc').label, 'Bitcoin (BTC)');
      expect(const PriceLink.coin('pepe').label, 'PEPE');
      expect(const PriceLink.fund('120503').label, 'AMFI scheme 120503');
    });

    test('a link fits only how its price is quoted', () {
      expect(gold22.fits(QuantityUnit.gram, 'INR'), true);
      expect(gold22.fits(QuantityUnit.tola, 'GBP'), true);
      expect(gold22.fits(QuantityUnit.unit, 'INR'), false);
      expect(
        const PriceLink.metal(
          'xau',
          unitGrams: 1,
        ).fits(QuantityUnit.unit, 'INR'),
        true,
      );
      expect(const PriceLink.coin('btc').fits(QuantityUnit.gram, 'USD'), false);
      expect(const PriceLink.fund('1').fits(QuantityUnit.unit, 'INR'), true);
      expect(const PriceLink.fund('1').fits(QuantityUnit.unit, 'USD'), false);
    });
  });

  group('items keep their link', () {
    Item gold({PriceLink? live, String currency = 'INR'}) => Item.held(
      name: 'Gold chain',
      currency: currency,
      holding: const Holding(quantity: 10, unit: QuantityUnit.gram, price: 1),
      type: AssetClass.metals,
      live: live,
    );

    test('through JSON', () {
      final i = gold(live: gold22);
      expect(Item.fromJson(i.toJson()), i);
      expect(i.toJson()['live'], {
        'feed': 'market',
        'symbol': 'xau',
        'purity': 0.916,
      });
    });

    test('files without one read as before', () {
      final j = gold().toJson();
      expect(j.containsKey('live'), false);
      expect(Item.fromJson(j).live, isNull);
    });

    test('a new value drops the link with the holding', () {
      final i = gold(live: gold22).copyWith(value: 5);
      expect(i.holding, isNull);
      expect(i.live, isNull);
      expect(gold(live: gold22).copyWith(name: 'Chain').live, gold22);
    });

    test('a link that no longer fits is dropped on reading', () {
      final j = gold(live: const PriceLink.coin('btc')).toJson();
      expect(Item.fromJson(j).live, isNull);
      final fund = Item.held(
        name: 'Fund',
        currency: 'USD',
        holding: const Holding(quantity: 1, unit: QuantityUnit.unit, price: 1),
        type: AssetClass.stocks,
        live: const PriceLink.fund('120503'),
      );
      expect(Item.fromJson(fund.toJson()).live, isNull);
    });
  });

  group('premiums', () {
    test('India adds the import duty to gold and silver', () {
      const p = MetalPremiums();
      expect(p.of('INR', 'xau'), 15);
      expect(p.of('INR', 'xag'), 15);
      expect(p.of('GBP', 'xau'), 0);
      expect(p.of('USD', 'xag'), 0);
    });

    test('the user’s own premium wins, and can go back', () {
      final p = const MetalPremiums().withValue('INR', 'xau', 12);
      expect(p.of('INR', 'xau'), 12);
      expect(p.isSet('INR', 'xau'), true);
      expect(p.of('INR', 'xag'), 15);
      final back = p.withValue('INR', 'xau', null);
      expect(back.isEmpty, true);
      expect(back.of('INR', 'xau'), 15);
    });

    test('settings keep them, and skip odd values', () {
      final s = const Settings(livePrices: false).copyWith(
        metalPremiums: const MetalPremiums({
          'GBP': {'xau': 3},
        }),
      );
      final back = Settings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.livePrices, false);
      expect(back.metalPremiums.of('GBP', 'xau'), 3);
      expect(const Settings().toJson().containsKey('metalPremiums'), false);
      expect(const Settings().toJson().containsKey('livePrices'), false);
      final odd = MetalPremiums.fromJson({
        'INR': {'xau': 500, 'xag': 'ten', 'xpt': 4},
        'USD': 3,
      });
      expect(odd.isEmpty, true);
    });
  });

  group('reading the sources', () {
    test('a market file gives the price of one unit of each code', () {
      // As exchange-api sent it for 26 Dec 2026.
      final m = parseMarketFile(
        jsonEncode({
          'date': '2026-12-26',
          'eur': {'xau': 0.00029483496, 'xag': 0.025198, 'btc': 0.000021878138},
        }),
        'EUR',
      );
      expect(m.date, DateTime(2026, 12, 26));
      expect(m['xau'], closeTo(3391.73, 0.01));
      expect(m['xag'], closeTo(39.686, 0.001));
      expect(m['btc'], closeTo(45707.73, 0.01));
    });

    test('a broken market file is an error, and bad numbers are skipped', () {
      expect(
        () => parseMarketFile('<html>', 'EUR'),
        throwsA(isA<PriceException>()),
      );
      final m = parseMarketFile(
        jsonEncode({
          'date': '2026-12-26',
          'eur': {'xau': 0, 'xag': -1, 'btc': 'x', 'eth': 1e-320},
        }),
        'EUR',
      );
      expect(m.prices, isEmpty);
    });

    test('AMFI’s file gives each scheme’s NAV and date', () {
      final navs = parseAmfi(amfiSample);
      expect(navs.length, 3);
      expect(navs['135762']!.value, 31.4089);
      expect(navs['135762']!.date, DateTime(2026, 12, 13));
      expect(navs['120503']!.name, 'Some Equity Fund - Direct Growth');
      expect(() => parseAmfi('nothing here'), throwsA(isA<PriceException>()));
    });

    test('Alpha Vantage’s quote, and its refusals', () {
      final q = parseGlobalQuote(
        jsonEncode({
          'Global Quote': {
            '05. price': '182.5000',
            '07. latest trading day': '2026-12-11',
          },
        }),
      );
      expect(q.price, 182.5);
      expect(q.date, DateTime(2026, 12, 11));
      expect(
        () =>
            parseGlobalQuote(jsonEncode({'Global Quote': <String, Object>{}})),
        throwsA(
          isA<PriceException>().having(
            (e) => e.message,
            'message',
            contains('doesn’t know'),
          ),
        ),
      );
      expect(
        () => parseGlobalQuote(jsonEncode({'Information': 'limit'})),
        throwsA(
          isA<PriceException>().having(
            (e) => e.message,
            'message',
            contains('25 requests a day'),
          ),
        ),
      );
    });
  });

  group('metal prices', () {
    test('per gram, tola and unit, with purity and premium', () {
      const ounce = 334144.0; // Rupees for a pure troy ounce.
      expect(
        metalPrice(ounce, QuantityUnit.gram, purity: 0.999),
        closeTo(10732.24, 0.01),
      );
      expect(
        metalPrice(ounce, QuantityUnit.gram, purity: 0.999, premium: 15),
        closeTo(12342.07, 0.01),
      );
      expect(
        metalPrice(ounce, QuantityUnit.tola, purity: 0.916, premium: 15),
        closeTo(131995.23, 0.01),
      );
      expect(
        metalPrice(ounce, QuantityUnit.troyOunce, purity: 1),
        closeTo(ounce, 1e-6),
      );
      expect(
        metalPrice(ounce, QuantityUnit.unit, purity: 1, unitGrams: 1),
        closeTo(ounce / gramsPerTroyOunce, 1e-6),
      );
    });

    test('tidy prices keep cents, and more places for small ones', () {
      expect(tidyPrice(12342.0691), 12342.07);
      expect(tidyPrice(0.123456), 0.1235);
      expect(tidyPrice(0.000012345678), 0.00001235);
    });
  });

  group('fetching', () {
    test('one market file per currency, by date, for many items', () async {
      final log = <Uri>[];
      final out = await priceAll(
        fakePrices(log: log),
        [
          const PriceRequest(gold22, QuantityUnit.gram, 'INR'),
          const PriceRequest(
            PriceLink.metal('xag'),
            QuantityUnit.kilogram,
            'INR',
          ),
          const PriceRequest(PriceLink.coin('btc'), QuantityUnit.unit, 'INR'),
          const PriceRequest(PriceLink.metal('xau'), QuantityUnit.gram, 'GBP'),
        ],
        date: today,
        today: today,
      );
      expect(log.map((u) => u.toString()), [
        'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2026-12-14/v1/currencies/inr.min.json',
        'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2026-12-14/v1/currencies/gbp.min.json',
      ]);
      expect(out.every((r) => r.ok), true);
      expect(out[0].price, 11316.65);
      expect(out[0].on, today);
      expect(out[0].source, 'exchange-api');
      // 1 kg of fine silver, with India's 15%.
      expect(
        out[1].price,
        tidyPrice(42.5 * 92 / gramsPerTroyOunce * 1000 * 0.999 * 1.15),
      );
      expect(out[2].price, 4508000);
      // Pounds, with no premium.
      expect(out[3].price, tidyPrice(3632 / 1.25 / gramsPerTroyOunce * 0.999));
    });

    test('the request names only the currency and the day', () async {
      final log = <Uri>[];
      await priceAll(
        fakePrices(log: log),
        [const PriceRequest(gold22, QuantityUnit.gram, 'INR')],
        date: DateTime(2026, 11, 1),
        today: today,
      );
      expect(log.single.query, isEmpty);
      expect(log.single.toString(), contains('@2026-11-01/'));
      expect(log.single.toString(), isNot(contains('xau')));
    });

    test('the mirror is tried when the first address fails', () async {
      final log = <Uri>[];
      final out = await priceAll(
        fakePrices(log: log, failHosts: {'cdn.jsdelivr.net'}),
        [const PriceRequest(gold22, QuantityUnit.gram, 'INR')],
        date: today,
        today: today,
      );
      expect(out.single.ok, true);
      expect(
        log.last.toString(),
        'https://2026-12-14.currency-api.pages.dev/v1/currencies/inr.min.json',
      );
    });

    test('a day with no file falls back to the day before', () async {
      final log = <Uri>[];
      final out = await priceAll(
        fakePrices(log: log, missing: {'2026-12-14'}),
        [const PriceRequest(gold22, QuantityUnit.gram, 'INR')],
        date: today,
        today: today,
      );
      expect(out.single.on, DateTime(2026, 12, 13));
      expect(log.length, 3);
    });

    test('offline, every item says so and nothing else is tried', () async {
      final log = <Uri>[];
      final out = await priceAll(
        fakePrices(log: log, failAll: true),
        [
          const PriceRequest(gold22, QuantityUnit.gram, 'INR'),
          const PriceRequest(PriceLink.coin('btc'), QuantityUnit.unit, 'INR'),
        ],
        date: today,
        today: today,
      );
      expect(out.every((r) => !r.ok), true);
      expect(out.first.problem, 'Could not fetch prices.');
      // Both addresses for the first day, once for both items.
      expect(log.length, 2);
    });

    test('a coin the file lacks is named', () async {
      final out = await priceAll(
        fakePrices(),
        [const PriceRequest(PriceLink.coin('nope'), QuantityUnit.unit, 'USD')],
        date: today,
        today: today,
      );
      expect(out.single.problem, 'No price for NOPE in USD.');
    });

    test('AMFI is fetched once, today only', () async {
      final log = <Uri>[];
      final source = fakePrices(log: log);
      final reqs = const [
        PriceRequest(PriceLink.fund('120503'), QuantityUnit.unit, 'INR'),
        PriceRequest(PriceLink.fund('135762'), QuantityUnit.unit, 'INR'),
        PriceRequest(PriceLink.fund('999999'), QuantityUnit.unit, 'INR'),
      ];
      final out = await priceAll(source, reqs, date: today, today: today);
      expect(log.length, 1);
      expect(log.single.host, 'portal.amfiindia.com');
      expect(out[0].price, 102.5);
      expect(out[0].on, DateTime(2026, 12, 13));
      expect(out[1].price, 31.4089);
      expect(out[2].problem, 'No fund with scheme code 999999.');

      log.clear();
      final old = await priceAll(
        source,
        reqs,
        date: DateTime(2026, 12, 1),
        today: today,
      );
      expect(log, isEmpty);
      expect(old.first.problem, contains('only the latest NAV'));
    });

    test('shares need a key, and London pence become pounds', () async {
      final log = <Uri>[];
      final none = await priceAll(
        fakePrices(log: log),
        [const PriceRequest(PriceLink.stock('IBM'), QuantityUnit.unit, 'USD')],
        date: today,
        today: today,
      );
      expect(log, isEmpty);
      expect(none.single.problem, contains('Alpha Vantage key'));

      final out = await priceAll(
        fakePrices(log: log),
        [
          const PriceRequest(
            PriceLink.stock('TSCO.LON', pence: true),
            QuantityUnit.unit,
            'GBP',
          ),
          const PriceRequest(
            PriceLink.stock('TSCO.LON', pence: true),
            QuantityUnit.unit,
            'GBP',
          ),
        ],
        date: today,
        today: today,
        alphaVantageKey: 'KEY1',
      );
      expect(out.first.price, 24.5);
      // One request for the symbol, though two items use it.
      expect(log.length, 1);
      expect(log.single.queryParameters, {
        'function': 'GLOBAL_QUOTE',
        'symbol': 'TSCO.LON',
        'apikey': 'KEY1',
      });
    });

    test('a daily limit from Alpha Vantage is passed on', () async {
      final out = await priceAll(
        fakePrices(alphaVantageBody: jsonEncode({'Information': 'limit'})),
        [const PriceRequest(PriceLink.stock('IBM'), QuantityUnit.unit, 'USD')],
        date: today,
        today: today,
        alphaVantageKey: 'k',
      );
      expect(out.single.problem, contains('25 requests a day'));
    });

    test('a link that doesn’t fit asks nothing', () async {
      final log = <Uri>[];
      final out = await priceAll(
        fakePrices(log: log),
        [
          const PriceRequest(
            PriceLink.fund('120503'),
            QuantityUnit.unit,
            'USD',
          ),
        ],
        date: today,
        today: today,
      );
      expect(log, isEmpty);
      expect(out.single.problem, contains('rupees'));
    });
  });

  group('app state', () {
    test(
      'uses the user’s premium and key, and keeps the key out of the data',
      () async {
        final keys = MemoryPriceKeyStore();
        final state = makeState(
          data: AppData(settings: const Settings(homeCurrency: 'INR')),
          prices: fakePrices(),
          priceKeys: keys,
        );
        await state.init();
        expect(state.livePricesAvailable, true);
        await state.setMetalPremium('INR', 'xau', 10);
        await state.setAlphaVantageKey('  SECRET  ');
        expect(keys.key, 'SECRET');
        expect(jsonEncode(state.data.toJson()), isNot(contains('SECRET')));
        final out = await state.fetchPrices(today, const [
          PriceRequest(PriceLink.metal('xau'), QuantityUnit.gram, 'INR'),
          PriceRequest(PriceLink.stock('IBM'), QuantityUnit.unit, 'USD'),
        ]);
        expect(
          out[0].price,
          tidyPrice(3632 * 92 / gramsPerTroyOunce * 0.999 * 1.1),
        );
        expect(out[1].price, 2450);
        await state.setAlphaVantageKey('');
        expect(keys.key, isNull);
        expect(state.alphaVantageKey, isNull);
      },
    );

    test('without a source, nothing is fetched', () async {
      final state = makeState();
      await state.init();
      expect(state.livePricesAvailable, false);
      final out = await state.fetchPrices(today, const [
        PriceRequest(PriceLink.metal('xau'), QuantityUnit.gram, 'INR'),
      ]);
      expect(out.single.ok, false);
    });

    test('a restore keeps this device’s live price setting', () async {
      final state = makeState(
        data: AppData(
          settings: const Settings(homeCurrency: 'INR', livePrices: false),
        ),
      );
      await state.init();
      await state.restore(
        AppData(
          settings: const Settings(
            homeCurrency: 'INR',
            metalPremiums: MetalPremiums({
              'INR': {'xau': 9},
            }),
          ),
        ),
      );
      expect(state.settings.livePrices, false);
      expect(state.settings.metalPremiums.of('INR', 'xau'), 9);
    });
  });

  group('key file', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('worthly-keys'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('saves, loads and deletes the key', () async {
      final store = FilePriceKeyStore(dir);
      expect(await store.load(), isNull);
      await store.save(' abc ');
      expect(await store.load(), 'abc');
      expect(jsonDecode(store.file.readAsStringSync()), {
        'alphaVantage': 'abc',
      });
      if (Platform.isLinux || Platform.isMacOS) {
        expect(store.file.statSync().mode & 0x3F, 0, reason: 'owner only');
      }
      await store.save('');
      expect(store.file.existsSync(), false);
    });

    test('a broken file reads as no key', () async {
      final store = FilePriceKeyStore(dir);
      store.file.writeAsStringSync('{not json');
      expect(await store.load(), isNull);
    });
  });
}
