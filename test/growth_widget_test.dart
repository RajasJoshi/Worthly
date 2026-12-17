// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';
import 'package:worthly/src/ui/growth_card.dart';
import 'package:worthly/src/ui/theme.dart';
import 'package:worthly/src/ui/widgets.dart';

import 'helpers.dart';
import 'widget_test.dart' show pumpApp;

/// Cash, euro shares and a mortgage over three months. In dollars: shares
/// grow by $20 (+$108 bought, −$88 from the euro), cash by $200, and $200
/// comes off the mortgage. A card balance of $200 starts in November.
AppData growthSample() => AppData(
  settings: const Settings(homeCurrency: 'USD'),
  entries: [
    entry(DateTime(2026, 9, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1000, type: AssetClass.cash),
      Item(
        name: 'Shares',
        currency: 'EUR',
        value: 1000,
        type: AssetClass.stocks,
      ),
      Item(
        name: 'Home loan',
        currency: 'USD',
        value: 5000,
        type: AssetClass.mortgage,
      ),
    ], id: 'sep'),
    entry(
      DateTime(2026, 10, 1),
      const [
        Item(name: 'Cash', currency: 'USD', value: 1200, type: AssetClass.cash),
        Item(
          name: 'Shares',
          currency: 'EUR',
          value: 1100,
          type: AssetClass.stocks,
        ),
        Item(
          name: 'Home loan',
          currency: 'USD',
          value: 4800,
          type: AssetClass.mortgage,
        ),
      ],
      rates: usdBase(eur: 1.10),
      id: 'oct',
    ),
    entry(
      DateTime(2026, 11, 1),
      const [
        Item(name: 'Cash', currency: 'USD', value: 1200, type: AssetClass.cash),
        Item(
          name: 'Shares',
          currency: 'EUR',
          value: 1100,
          type: AssetClass.stocks,
        ),
        Item(
          name: 'Home loan',
          currency: 'USD',
          value: 4800,
          type: AssetClass.mortgage,
        ),
        Item(name: 'Card', currency: 'USD', value: 200, type: AssetClass.card),
      ],
      rates: usdBase(eur: 1.00),
      id: 'nov',
    ),
  ],
);

Future<void> openBreakdown(WidgetTester tester) async {
  await tester.tap(find.text('Breakdown').first);
  await tester.pumpAndSettle();
}

Future<void> showGrowth(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Tap a type to chart it.'),
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('breakdown shows growth by type with the currency split', (
    tester,
  ) async {
    await pumpApp(tester, data: growthSample());
    await openBreakdown(tester);
    expect(find.text('Growth by type'), findsOneWidget);
    expect(find.text('From 1 Sep 2026 to 1 Nov 2026, in USD.'), findsOneWidget);
    // Net worth went from −$2,920 to −$2,700: no percentage of a negative.
    // Year by year shows the same change for 2026, so look in this section.
    expect(
      find.descendant(
        of: find.byType(GrowthByTypeSection),
        matching: find.text(r'+$220'),
      ),
      findsOneWidget,
    );
    // Shares: +$20 in all, +$108 from balances, −$88 from the euro.
    expect(find.text(r'+$20 (+1.9%)'), findsOneWidget);
    expect(find.text(r'+$108'), findsOneWidget);
    expect(find.text('−\$88'), findsNWidgets(2));
    // Cash grew 20% with no currency part, so no split line for it.
    expect(find.text(r'+$200 (+20.0%)'), findsOneWidget);
    // The mortgage paid down is a rise, with no percentage.
    expect(find.text(r'+$200'), findsOneWidget);
    expect(find.text('−\$200'), findsOneWidget);
    expect(find.textContaining('paying it down shows as a rise'), findsOne);
    // The largest asset type is charted first.
    expect(find.text('Cash and bank over time'), findsOneWidget);
  });

  testWidgets('tapping a type charts it', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, data: growthSample());
    await openBreakdown(tester);
    await showGrowth(tester);
    await tester.tap(find.text('Mortgage').last);
    await tester.pumpAndSettle();
    expect(find.text('Mortgage over time'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Mortgage chart, 3 entries, from \$5,000'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(find.text('Mortgage').last),
      matchesSemantics(
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        onTapHint: 'chart it',
        label: 'Mortgage\n\$4,800\n+\$200',
      ),
    );
    semantics.dispose();
  });

  testWidgets('the range picks which entries count', (tester) async {
    await pumpApp(tester, data: growthSample());
    await openBreakdown(tester);
    await showGrowth(tester);
    // Today is 14 Dec 2026, so 6 months starts on 14 Jun: all three.
    await tester.tap(find.text('6 months').last);
    await tester.pumpAndSettle();
    expect(find.text('From 1 Sep 2026 to 1 Nov 2026, in USD.'), findsOneWidget);
  });

  testWidgets('one entry in range: a note instead of growth', (tester) async {
    final data = growthSample();
    await pumpApp(
      tester,
      data: data.copyWith(entries: data.entries.take(1).toList()),
    );
    await openBreakdown(tester);
    expect(
      find.text(
        'Growth by type shows once two entries in this range have rates.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('hidden amounts hide growth too', (tester) async {
    await pumpApp(tester, data: growthSample());
    await openBreakdown(tester);
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('%)'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.text(mask), findsWidgets);
  });

  testWidgets('phone with large text: growth wraps instead of overflowing', (
    tester,
  ) async {
    // The section alone, so only its own layout is checked here.
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = makeState(data: growthSample());
    await state.init();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(
            body: PageBody(children: [GrowthByTypeSection()]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await showGrowth(tester);
    await tester.tap(find.text('Credit cards'));
    await tester.pumpAndSettle();
    expect(find.text('Credit cards over time'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark mode renders growth', (tester) async {
    final data = growthSample();
    await pumpApp(
      tester,
      data: data.copyWith(
        settings: const Settings(
          homeCurrency: 'USD',
          appearance: Appearance.dark,
        ),
      ),
    );
    await openBreakdown(tester);
    expect(find.text('Growth by type'), findsOneWidget);
  });
}
