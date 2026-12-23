// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/model.dart';

import 'entry_screen_test.dart' show openNewEntry, phone;
import 'helpers.dart';
import 'widget_test.dart' show pumpApp;

/// Gold by weight, gold by value and cash, in rupees.
AppData goldData() => AppData(
  settings: const Settings(homeCurrency: 'INR'),
  entries: [
    entry(DateTime(2026, 11, 1), [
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
      const Item(
        name: 'Digital gold',
        currency: 'INR',
        value: 30000,
        type: AssetClass.metals,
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

Item saved(AppState state, String name) =>
    state.entries.last.items.firstWhere((i) => i.name == name);

Future<void> save(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Save entry'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save entry'));
  await tester.pumpAndSettle();
}

/// The widget that screen readers call [label].
Finder labelled(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

/// The text field that screen readers call [label].
Finder field(String label) =>
    find.descendant(of: labelled(label), matching: find.byType(TextField));

/// Picks [option] in the dropdown read out as [label].
Future<void> pick(WidgetTester tester, String label, String option) async {
  await tester.tap(labelled(label).last);
  await tester.pumpAndSettle();
  // Long menus build only what fits, so scroll to the option first.
  if (find.text(option).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(option),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  group('phone', () {
    testWidgets('gold shows its weight and price, which carry forward', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: goldData(), size: phone);
      await openNewEntry(tester);
      final weight = field('Weight of Gold coins');
      final price = field('Price per g of Gold coins');
      expect(weight, findsOneWidget);
      expect(price, findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('7500'), findsOneWidget);
      expect(find.text('now ₹1,50,000'), findsOneWidget);

      // Only today's price changes.
      await tester.enterText(find.text('7500'), '7800');
      await tester.pumpAndSettle();
      expect(find.text('now ₹1,56,000'), findsOneWidget);
      expect(find.text('+₹6,000 (+4.0%)'), findsOneWidget);

      await save(tester);
      final gold = saved(state, 'Gold coins');
      expect(gold.holding?.quantity, 20);
      expect(gold.holding?.price, 7800);
      expect(gold.value, 156000);
      expect(saved(state, 'Digital gold').holding, isNull);
    });

    testWidgets('Next moves from weight to price to the next value', (
      tester,
    ) async {
      await pumpApp(tester, data: goldData(), size: phone);
      await openNewEntry(tester);
      final fields = find.byType(TextField);
      // Weight, price, digital gold, savings and money added.
      expect(fields, findsNWidgets(5));
      await tester.tap(fields.at(0));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.at(1)).focusNode!.hasFocus, true);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.at(2)).focusNode!.hasFocus, true);
    });

    testWidgets('an item can be switched to weight in its sheet', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: goldData(), size: phone);
      await openNewEntry(tester);
      await tester.tap(find.text('Digital gold'));
      await tester.pumpAndSettle();
      expect(find.text('Edit item'), findsOneWidget);
      await pick(tester, 'Enter Digital gold as', 'Weight × price');
      await pick(tester, 'Unit of weight of Digital gold', 'tolas');
      await tester.enterText(field('Weight of Digital gold'), '0.5');
      await tester.enterText(field('Price per tola of Digital gold'), '88000');
      await tester.pumpAndSettle();
      expect(find.text('Worth ₹44,000'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('now ₹44,000'), findsOneWidget);

      await save(tester);
      final item = saved(state, 'Digital gold');
      expect(item.holding?.unit, QuantityUnit.tola);
      expect(item.value, 44000);
    });

    testWidgets('a weight and price must both be typed', (tester) async {
      await pumpApp(tester, data: goldData(), size: phone);
      await openNewEntry(tester);
      await tester.enterText(find.text('7500'), '');
      await tester.pumpAndSettle();
      expect(find.text('Type the weight and price'), findsOneWidget);
      await save(tester);
      expect(
        find.text('Enter the price per g of “Gold coins”.'),
        findsOneWidget,
      );
    });

    testWidgets('hidden amounts hide the weight and price too', (tester) async {
      await pumpApp(tester, data: goldData(), size: phone);
      await openNewEntry(tester);
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.pumpAndSettle();
      for (final i in [0, 1]) {
        final f = tester.widget<TextField>(find.byType(TextField).at(i));
        expect(f.obscureText, isTrue);
      }
      expect(find.textContaining('1,50,000'), findsNothing);
    });
  });

  group('computer', () {
    testWidgets('gold by weight has its weight and price under it', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: goldData());
      await openNewEntry(tester);
      expect(find.text('Enter as'), findsOneWidget);
      await tester.enterText(field('Weight of Gold coins'), '25');
      await tester.pumpAndSettle();
      // The value column shows what weight and price come to.
      expect(find.text('₹1,87,500'), findsWidgets);
      await save(tester);
      expect(saved(state, 'Gold coins').value, 187500);
    });

    testWidgets('the value field’s menu switches an item to weight', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: goldData());
      await openNewEntry(tester);
      // Cash takes a value only, so only gold has the menu.
      expect(find.byTooltip('Enter Savings as'), findsNothing);
      await tester.tap(find.byTooltip('Enter Digital gold as'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weight × price').last);
      await tester.pumpAndSettle();
      expect(find.text('Enter as'), findsNWidgets(2));
      await tester.enterText(field('Weight of Digital gold'), '4');
      await tester.enterText(field('Price per g of Digital gold'), '7600');
      await tester.pumpAndSettle();
      await save(tester);
      final item = saved(state, 'Digital gold');
      expect(item.holding?.quantity, 4);
      expect(item.value, 30400);
    });

    testWidgets('going back to value keeps what weight and price came to', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: goldData());
      await openNewEntry(tester);
      await pick(tester, 'Enter Gold coins as', 'Value');
      expect(field('Weight of Gold coins'), findsNothing);
      expect(find.text('150000'), findsOneWidget);
      await save(tester);
      final gold = saved(state, 'Gold coins');
      expect(gold.holding, isNull);
      expect(gold.value, 150000);
    });

    testWidgets('picking an ISA goes back to value and keeps the total', (
      tester,
    ) async {
      final data = AppData(
        settings: const Settings(homeCurrency: 'GBP'),
        entries: [
          entry(DateTime(2026, 11, 1), [
            Item.held(
              name: 'Shares',
              currency: 'GBP',
              holding: const Holding(
                quantity: 100,
                unit: QuantityUnit.unit,
                price: 50,
              ),
              type: AssetClass.stocks,
            ),
          ], rates: const Rates(base: 'GBP')),
        ],
      );
      final state = await pumpApp(tester, data: data);
      await openNewEntry(tester);
      expect(field('Units of Shares'), findsOneWidget);
      await pick(tester, 'Type of Shares', 'Stocks and Shares ISA');
      expect(field('Units of Shares'), findsNothing);
      // An ISA has no menu to switch to units.
      expect(find.byTooltip('Enter Shares as'), findsNothing);
      expect(find.text('5000'), findsOneWidget);
      await save(tester);
      final item = saved(state, 'Shares');
      expect(item.holding, isNull);
      expect(item.kind?.id, 'uk-ss-isa');
      expect(item.value, 5000);
    });

    testWidgets('a new item picked as gold starts with weight', (tester) async {
      await pumpApp(tester, data: goldData());
      await openNewEntry(tester);
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name').last,
        'Ring',
      );
      await tester.pumpAndSettle();
      await pick(tester, 'Type of Ring', 'Gold and metals');
      expect(field('Weight of Ring'), findsOneWidget);
    });
  });
}
