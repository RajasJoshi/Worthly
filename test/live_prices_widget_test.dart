// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/live_prices.dart';
import 'package:worthly/src/model.dart';

import 'entry_screen_test.dart' show openNewEntry, phone;
import 'helpers.dart';
import 'holding_entry_test.dart' show field, save, saved;
import 'price_fakes.dart';
import 'widget_test.dart' show pumpApp;

const gold22 = PriceLink.metal('xau', purity: 0.916);

/// 22 carat gold coins by weight, maybe linked to the gold price, and
/// savings, in rupees.
AppData linkedGold({
  PriceLink? live = gold22,
  bool livePrices = true,
  AccountKind? kind,
}) => AppData(
  settings: Settings(homeCurrency: 'INR', livePrices: livePrices),
  entries: [
    entry(DateTime(2026, 11, 1), [
      kind == null
          ? Item.held(
              name: 'Gold coins',
              currency: 'INR',
              holding: const Holding(
                quantity: 20,
                unit: QuantityUnit.gram,
                price: 7500,
              ),
              type: AssetClass.metals,
              live: live,
            )
          : Item.held(
              name: 'Gold bonds',
              currency: 'INR',
              holding: const Holding(
                quantity: 10,
                unit: QuantityUnit.unit,
                price: 7000,
              ),
              type: AssetClass.metals,
              kind: kind,
              live: live,
            ),
      const Item(
        name: 'Savings',
        currency: 'INR',
        value: 100000,
        type: AssetClass.cash,
      ),
    ], rates: const Rates(base: 'INR')),
  ],
);

/// 22 carat gold in rupees on 14 Dec 2026 in the fake: the world price
/// plus India's 15%.
const gold22Inr = '11316.65';

void main() {
  group('phone', () {
    testWidgets('a new entry fills the live gold price', (tester) async {
      final state = await pumpApp(
        tester,
        data: linkedGold(),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      expect(find.text(gold22Inr), findsOneWidget);
      expect(find.text('Gold, 22 carat (916)'), findsOneWidget);
      expect(
        find.text('Live price for 14 Dec 2026, from exchange-api'),
        findsOneWidget,
      );
      expect(find.text('Live prices filled for 1 item.'), findsOneWidget);

      await save(tester);
      final gold = saved(state, 'Gold coins');
      expect(gold.holding!.price, 11316.65);
      expect(gold.value, closeTo(226333, 0.01));
      expect(gold.live, gold22);
    });

    testWidgets('fetched prices don’t count as changes', (tester) async {
      await pumpApp(
        tester,
        data: linkedGold(),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard this entry?'), findsNothing);
      expect(find.text('New entry'), findsWidgets);
    });

    testWidgets('a price that can’t be fetched stays, with the reason', (
      tester,
    ) async {
      await pumpApp(
        tester,
        data: linkedGold(),
        size: phone,
        prices: fakePrices(failMarket: true),
      );
      await openNewEntry(tester);
      expect(find.text('7500'), findsOneWidget);
      expect(find.text('Could not fetch prices.'), findsOneWidget);
      expect(
        find.text(
          'Could not fetch live prices. The prices from before are kept.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('with fetching off, Update prices fetches them', (
      tester,
    ) async {
      final log = <Uri>[];
      await pumpApp(
        tester,
        data: linkedGold(livePrices: false),
        size: phone,
        prices: fakePrices(log: log),
      );
      await openNewEntry(tester);
      expect(log, isEmpty);
      expect(find.text('7500'), findsOneWidget);
      expect(
        find.textContaining('Fetching them is off in Settings.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Update prices'));
      await tester.pumpAndSettle();
      expect(log.length, 1);
      expect(find.text(gold22Inr), findsOneWidget);
    });

    testWidgets('linking an item fetches its price at once', (tester) async {
      final state = await pumpApp(
        tester,
        data: linkedGold(live: null),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      expect(find.text('7500'), findsOneWidget);
      await tester.tap(find.text('Use a live price'));
      await tester.pumpAndSettle();
      expect(find.text('Live price of Gold coins'), findsOneWidget);
      // Gold is offered first for gold by weight.
      expect(find.text('Gold price'), findsOneWidget);
      expect(find.textContaining('plus 15% for India’s import duty'), findsOne);
      await tester.tap(find.text('24 carat (999)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('22 carat (916)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use'));
      await tester.pumpAndSettle();
      expect(find.text(gold22Inr), findsOneWidget);
      await save(tester);
      expect(saved(state, 'Gold coins').live, gold22);
    });

    testWidgets('a typed price wins and keeps the link', (tester) async {
      final state = await pumpApp(
        tester,
        data: linkedGold(),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      await tester.enterText(field('Price per g of Gold coins'), '11000');
      await tester.pumpAndSettle();
      expect(
        find.text('Live price for 14 Dec 2026, from exchange-api'),
        findsNothing,
      );
      await save(tester);
      final gold = saved(state, 'Gold coins');
      expect(gold.holding!.price, 11000);
      expect(gold.live, gold22);
    });

    testWidgets('choosing to type the price unlinks it', (tester) async {
      final state = await pumpApp(
        tester,
        data: linkedGold(),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      await tester.tap(find.text('Gold, 22 carat (916)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gold price'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I type the price').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use'));
      await tester.pumpAndSettle();
      expect(find.text('Use a live price'), findsOneWidget);
      await save(tester);
      expect(saved(state, 'Gold coins').live, isNull);
    });

    testWidgets('sovereign gold bonds are priced per gram', (tester) async {
      final sgb = AccountKind.fromId('in-sgb')!;
      final state = await pumpApp(
        tester,
        data: linkedGold(live: null, kind: sgb),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      await tester.tap(find.text('Use a live price'));
      await tester.pumpAndSettle();
      expect(find.text('Each sovereign gold bond unit is 1 gram.'), findsOne);
      await tester.tap(find.text('Use'));
      await tester.pumpAndSettle();
      // 24 carat (999) per gram, plus 15%.
      expect(find.text('12342.07'), findsOneWidget);
      await save(tester);
      expect(
        saved(state, 'Gold bonds').live,
        const PriceLink.metal('xau', unitGrams: 1),
      );
    });

    testWidgets('items entered by value get no live price', (tester) async {
      await pumpApp(
        tester,
        data: linkedGold(),
        size: phone,
        prices: fakePrices(),
      );
      await openNewEntry(tester);
      // Only the gold has the button; the savings don't.
      expect(find.byIcon(Icons.sell_outlined), findsOneWidget);
    });

    testWidgets('without a price source there is no live price', (
      tester,
    ) async {
      await pumpApp(tester, data: linkedGold(), size: phone);
      await openNewEntry(tester);
      expect(find.text('7500'), findsOneWidget);
      expect(find.byIcon(Icons.sell_outlined), findsNothing);
      expect(find.text('Update prices'), findsNothing);
    });
  });

  group('computer', () {
    testWidgets('the link shows beside the price', (tester) async {
      await pumpApp(tester, data: linkedGold(), prices: fakePrices());
      await openNewEntry(tester);
      expect(find.text('Gold, 22 carat (916)'), findsOneWidget);
      expect(find.text(gold22Inr), findsOneWidget);
    });
  });

  group('settings', () {
    Future<void> openLivePrices(WidgetTester tester) async {
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Alpha Vantage key'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapIn(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('show India’s premium and change it', (tester) async {
      final state = await pumpApp(
        tester,
        data: linkedGold(),
        prices: fakePrices(),
        priceKeys: MemoryPriceKeyStore(),
      );
      await openLivePrices(tester);
      expect(find.text('Gold in INR'), findsOneWidget);
      expect(
        find.text(
          'The world price plus 15% for India’s import duty (10% customs duty and 5% cess).',
        ),
        findsNWidgets(2),
      );
      await tapIn(tester, find.text('Gold in INR'));
      await tester.enterText(find.byType(TextField).last, '12');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(state.settings.metalPremiums.of('INR', 'xau'), 12);
      expect(find.text('The world price plus 12%.'), findsOneWidget);
    });

    testWidgets('keep the Alpha Vantage key out of the data', (tester) async {
      final keys = MemoryPriceKeyStore();
      final state = await pumpApp(
        tester,
        data: linkedGold(),
        prices: fakePrices(),
        priceKeys: keys,
      );
      await openLivePrices(tester);
      await tapIn(tester, find.text('Alpha Vantage key'));
      await tester.enterText(find.byType(TextField).last, 'ABC123');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(keys.key, 'ABC123');
      expect(state.alphaVantageKey, 'ABC123');
      expect(
        find.text('Set. Kept on this device only, not in backups.'),
        findsOneWidget,
      );
      expect(state.data.toJson().toString(), isNot(contains('ABC123')));
    });

    testWidgets('turn fetching off', (tester) async {
      final state = await pumpApp(
        tester,
        data: linkedGold(),
        prices: fakePrices(),
      );
      await openLivePrices(tester);
      await tapIn(tester, find.text('Fetch live prices for new entries'));
      expect(state.settings.livePrices, false);
    });
  });
}
