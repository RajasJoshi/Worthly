// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/model.dart';

import 'helpers.dart';

const gold = Holding(quantity: 20, unit: QuantityUnit.gram, price: 7500);

void main() {
  group('ways to enter each type', () {
    test('gold starts with weight, crypto with coins', () {
      expect(amountModes(AssetClass.metals).first, AmountMode.weight);
      expect(amountModes(AssetClass.metals), contains(AmountMode.value));
      expect(amountModes(AssetClass.crypto).first, AmountMode.units);
      expect(amountModes(AssetClass.crypto), contains(AmountMode.value));
    });

    test('stocks start with value and can take units', () {
      expect(amountModes(AssetClass.stocks), [
        AmountMode.value,
        AmountMode.units,
      ]);
    });

    test('cash, property, vehicles and debts take a value only', () {
      for (final t in [
        AssetClass.cash,
        AssetClass.property,
        AssetClass.vehicles,
        ...AssetClass.debts,
      ]) {
        expect(amountModes(t), [AmountMode.value], reason: t.label);
      }
    });

    test('sovereign gold bonds start with units', () {
      final sgb = AccountKind.fromId('in-sgb')!;
      expect(amountModes(sgb.type, kind: sgb).first, AmountMode.units);
    });

    test('ISAs, pensions and other account types take a value only', () {
      for (final k in accountKinds) {
        if (k.id == 'in-sgb') continue;
        expect(amountModes(k.type, kind: k), [AmountMode.value], reason: k.id);
      }
      // Stocks with no account type can still be entered by units.
      expect(amountModes(AssetClass.stocks), contains(AmountMode.units));
    });

    test('a holding on an ISA is dropped and its value kept', () {
      final i = Item.fromJson({
        'name': 'Vanguard ISA',
        'currency': 'GBP',
        'value': 20000,
        'type': 'stocks',
        'kind': 'uk-ss-isa',
        'holding': {'quantity': 100, 'unit': 'units', 'price': 200},
      });
      expect(i.holding, isNull);
      expect(i.value, 20000);
    });

    test('every type can be entered by value', () {
      for (final t in AssetClass.values) {
        expect(amountModes(t), contains(AmountMode.value), reason: t.label);
      }
    });
  });

  group('units', () {
    test('ids are unique and read back', () {
      final ids = {for (final u in QuantityUnit.values) u.id};
      expect(ids, hasLength(QuantityUnit.values.length));
      for (final u in QuantityUnit.values) {
        expect(QuantityUnit.fromId(u.id), u);
      }
      expect(QuantityUnit.fromId('carat'), isNull);
    });

    test('spreadsheet words are understood', () {
      expect(QuantityUnit.parse('grams'), QuantityUnit.gram);
      expect(QuantityUnit.parse(' G '), QuantityUnit.gram);
      expect(QuantityUnit.parse('gms'), QuantityUnit.gram);
      expect(QuantityUnit.parse('Tolas'), QuantityUnit.tola);
      expect(QuantityUnit.parse('oz'), QuantityUnit.troyOunce);
      expect(QuantityUnit.parse('troy ounces'), QuantityUnit.troyOunce);
      expect(QuantityUnit.parse('kg'), QuantityUnit.kilogram);
      expect(QuantityUnit.parse('shares'), QuantityUnit.unit);
      expect(QuantityUnit.parse('coins'), QuantityUnit.unit);
      expect(QuantityUnit.parse('carats'), isNull);
      expect(QuantityUnit.parse(''), isNull);
    });

    test('a tola is about 11.66 grams and a troy ounce 31.10', () {
      expect(QuantityUnit.tola.grams, closeTo(11.6638, 1e-4));
      expect(QuantityUnit.troyOunce.grams, closeTo(31.1035, 1e-4));
    });

    test('quantities are written with their unit', () {
      expect(formatQuantity(20, QuantityUnit.gram, AssetClass.metals), '20 g');
      expect(
        formatQuantity(1.5, QuantityUnit.tola, AssetClass.metals),
        '1.5 tolas',
      );
      expect(formatQuantity(1, QuantityUnit.tola, AssetClass.metals), '1 tola');
      expect(
        formatQuantity(0.25, QuantityUnit.unit, AssetClass.crypto),
        '0.25 coins',
      );
      expect(
        formatQuantity(1200, QuantityUnit.unit, AssetClass.stocks),
        '1,200 units',
      );
      expect(
        formatQuantity(
          150000,
          QuantityUnit.unit,
          AssetClass.stocks,
          indian: true,
        ),
        '1,50,000 units',
      );
    });
  });

  group('items with a holding', () {
    test('are worth the quantity times the price', () {
      final i = Item.held(
        name: 'Gold coins',
        currency: 'INR',
        holding: gold,
        type: AssetClass.metals,
      );
      expect(i.value, 150000);
      expect(i.mode, AmountMode.weight);
    });

    test('round-trip through JSON', () {
      final i = Item.held(
        name: 'Gold coins',
        currency: 'INR',
        holding: gold,
        type: AssetClass.metals,
      );
      final back = Item.fromJson(
        jsonDecode(jsonEncode(i.toJson())) as Map<String, dynamic>,
      );
      expect(back, i);
      expect(back.holding, gold);
    });

    test('still write the value, which older versions read', () {
      final j = Item.held(
        name: 'Gold coins',
        currency: 'INR',
        holding: gold,
        type: AssetClass.metals,
      ).toJson();
      expect(j['value'], 150000);
      expect(j['holding'], {'quantity': 20.0, 'unit': 'g', 'price': 7500.0});
    });

    test('items from older files have no holding', () {
      final i = Item.fromJson({
        'name': 'Gold',
        'currency': 'INR',
        'value': 140000,
        'type': 'metals',
      });
      expect(i.holding, isNull);
      expect(i.mode, AmountMode.value);
      expect(i.value, 140000);
      expect(i.toJson().containsKey('holding'), isFalse);
    });

    test('the value is worked out from the holding when read', () {
      final i = Item.fromJson({
        'name': 'Gold',
        'currency': 'INR',
        'value': 1,
        'type': 'metals',
        'holding': {'quantity': 10, 'unit': 'g', 'price': 7000},
      });
      expect(i.value, 70000);
    });

    test('an unknown unit keeps the stored value', () {
      final i = Item.fromJson({
        'name': 'Gold',
        'currency': 'INR',
        'value': 70000,
        'type': 'metals',
        'holding': {'quantity': 50, 'unit': 'carat', 'price': 1400},
      });
      expect(i.holding, isNull);
      expect(i.value, 70000);
    });

    test('a holding on a type entered by value only is dropped', () {
      final i = Item.fromJson({
        'name': 'Savings',
        'currency': 'INR',
        'value': 5000,
        'type': 'cash',
        'holding': {'quantity': 10, 'unit': 'g', 'price': 100},
      });
      expect(i.holding, isNull);
      expect(i.value, 5000);
    });

    test('odd holdings are ignored, never stopping the file', () {
      for (final h in <Object?>[
        'twenty grams',
        {'quantity': -1, 'unit': 'g', 'price': 10},
        {'quantity': 1, 'unit': 'g', 'price': -10},
        {'quantity': '1', 'unit': 'g', 'price': 10},
        {'quantity': 1e300, 'unit': 'g', 'price': 1e300},
        {'quantity': 1, 'price': 10},
      ]) {
        final i = Item.fromJson({
          'name': 'Gold',
          'currency': 'USD',
          'value': 42,
          'type': 'metals',
          'holding': h,
        });
        expect(i.holding, isNull, reason: '$h');
        expect(i.value, 42);
      }
    });

    test('a new value drops the holding, as the two would disagree', () {
      final i = Item.held(
        name: 'Gold',
        currency: 'INR',
        holding: gold,
        type: AssetClass.metals,
      );
      expect(i.copyWith(name: 'Coins').holding, gold);
      expect(i.copyWith(value: 10).holding, isNull);
    });

    test('count in totals by their value', () {
      final e = entry(DateTime(2026, 12, 1), [
        Item.held(
          name: 'Gold',
          currency: 'USD',
          holding: const Holding(
            quantity: 2,
            unit: QuantityUnit.troyOunce,
            price: 2000,
          ),
          type: AssetClass.metals,
        ),
        const Item(name: 'Cash', currency: 'USD', value: 1000),
      ]);
      expect(entryNet(e, 'USD'), 5000);
    });

    test('a whole file with holdings reads back the same', () {
      final data = AppData(
        settings: const Settings(homeCurrency: 'INR'),
        entries: [
          entry(DateTime(2026, 12, 1), [
            Item.held(
              name: 'Gold',
              currency: 'INR',
              holding: gold,
              type: AssetClass.metals,
            ),
            Item.held(
              name: 'Bitcoin',
              currency: 'USD',
              holding: const Holding(
                quantity: 0.05,
                unit: QuantityUnit.unit,
                price: 98000,
              ),
              type: AssetClass.crypto,
            ),
          ]),
        ],
      );
      final back = AppData.fromJson(
        jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
      );
      expect(back.entries.single.items, data.entries.single.items);
    });
  });
}
