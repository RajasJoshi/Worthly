// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/csv.dart';
import 'package:worthly/src/export.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/xlsx.dart';

import 'helpers.dart';

AppData withHoldings() => AppData(
  settings: const Settings(homeCurrency: 'INR'),
  entries: [
    entry(DateTime(2026, 11, 1), [
      const Item(name: 'Savings', currency: 'INR', value: 250000),
      Item.held(
        name: 'Gold coins',
        currency: 'INR',
        holding: const Holding(
          quantity: 20,
          unit: QuantityUnit.gram,
          price: 7500,
        ),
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
      Item.held(
        name: 'Bangles',
        currency: 'INR',
        holding: const Holding(
          quantity: 2.5,
          unit: QuantityUnit.tola,
          price: 87000,
        ),
        type: AssetClass.metals,
      ),
      const Item(
        name: 'Digital gold',
        currency: 'INR',
        value: 30000,
        type: AssetClass.metals,
      ),
    ], rates: Rates(base: 'INR', values: const {'USD': 90})),
  ],
);

void main() {
  test('export adds quantity, unit and price columns when needed', () {
    final t = exportTable(withHoldings());
    expect(t.headers.sublist(t.headers.length - 3), [
      'Quantity',
      'Unit',
      'Price per unit',
    ]);
    final gold = t.rows[1];
    expect(gold.sublist(gold.length - 3), [20.0, 'grams', 7500.0]);
    expect(gold[5], 150000.0);
    final savings = t.rows[0];
    expect(savings.sublist(savings.length - 3), [null, null, null]);
  });

  test('files without holdings keep the old columns', () {
    final t = exportTable(
      AppData(
        settings: const Settings(homeCurrency: 'USD'),
        entries: [
          entry(DateTime(2026, 11, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 10),
          ]),
        ],
      ),
    );
    expect(t.headers, isNot(contains('Quantity')));
    expect(t.headers, hasLength(8));
  });

  for (final (name, bytes) in [
    ('export.csv', csvBytes),
    ('export.xlsx', xlsxBytes),
  ]) {
    test('$name imports back with weights, units and prices', () {
      final data = withHoldings();
      final t = readTable(name, bytes(data));
      final m = guessMapping(
        t.headers,
        homeCurrency: 'INR',
        today: DateTime(2026, 12, 23),
      );
      expect([m.quantity, m.unit, m.price], [8, 9, 10]);
      expect(m.value, 5);
      expect(m.name, 1);
      final rows = checkImport(t, m).rows;
      expect([for (final r in rows) r.item], data.entries.single.items);
    });
  }

  ImportTable table(String csv) => readTable('x.csv', utf8.encode(csv));
  ImportMapping guess(ImportTable t) =>
      guessMapping(t.headers, homeCurrency: 'INR', today: DateTime(2026, 12));

  test('a row with a weight and a price needs no value', () {
    final t = table(
      'Date,Item,Type,Currency,Weight,Unit,Price per unit\n'
      '2026-12-01,Gold chain,Gold,INR,12.5,g,7600\n',
    );
    final m = guess(t);
    expect(m.value, -1);
    final item = checkImport(t, m).rows.single.item;
    expect(item.type, AssetClass.metals);
    expect(item.holding?.unit, QuantityUnit.gram);
    expect(item.value, 95000);
  });

  test('without a unit column, a quantity is a number of units', () {
    final t = table(
      'Date,Item,Type,Currency,Value,Quantity,Price\n'
      '2026-12-01,Ether,Crypto,USD,6000,2,3000\n',
    );
    final item = checkImport(t, guess(t)).rows.single.item;
    expect(item.holding?.unit, QuantityUnit.unit);
    expect(item.value, 6000);
  });

  test('a type entered by value only keeps its value, not the quantity', () {
    final t = table(
      'Date,Item,Type,Currency,Value,Quantity,Unit,Price per unit\n'
      '2026-12-01,Savings,Cash,INR,5000,10,g,100\n',
    );
    final item = checkImport(t, guess(t)).rows.single.item;
    expect(item.holding, isNull);
    expect(item.value, 5000);
  });

  test('an unknown unit keeps the value and drops the quantity', () {
    final t = table(
      'Date,Item,Type,Currency,Value,Quantity,Unit,Price per unit\n'
      '2026-12-01,Ring,Gold,INR,70000,10,carats,7000\n',
    );
    final item = checkImport(t, guess(t)).rows.single.item;
    expect(item.holding, isNull);
    expect(item.value, 70000);
  });

  test('a price on its own is no quantity', () {
    final t = table(
      'Date,Item,Type,Currency,Value,Price\n'
      '2026-12-01,Gold,Gold,INR,70000,7000\n',
    );
    final m = guess(t);
    expect(m.quantity, -1);
    final item = checkImport(t, m).rows.single.item;
    expect(item.holding, isNull);
    expect(item.value, 70000);
  });
}
