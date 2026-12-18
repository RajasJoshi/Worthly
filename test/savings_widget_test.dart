// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';
import 'package:worthly/src/ui/import_page.dart';
import 'package:worthly/src/ui/savings_card.dart';
import 'package:worthly/src/ui/theme.dart';
import 'package:worthly/src/ui/widgets.dart';

import 'helpers.dart';
import 'widget_test.dart' show pumpApp, sample, openHistory;

Item _cash(double v) =>
    Item(name: 'Cash', currency: 'USD', value: v, type: AssetClass.cash);
Item _fund(double v) =>
    Item(name: 'Fund', currency: 'USD', value: v, type: AssetClass.stocks);

/// A quarter's saving of $1,500 three times, while the fund goes up, down
/// and up again. Net worth goes from $10,000 to $15,700.
AppData savingsSample({bool skipApril = false}) => AppData(
  settings: const Settings(homeCurrency: 'USD'),
  entries: [
    entry(DateTime(2026, 1, 1), [_cash(1000), _fund(9000)], id: 'jan'),
    entry(
      DateTime(2026, 4, 1),
      [_cash(2500), _fund(9600)],
      id: 'apr',
      added: skipApril ? null : const MoneyAdded(1500, 'USD'),
    ),
    entry(
      DateTime(2026, 7, 1),
      [_cash(4000), _fund(9300)],
      id: 'jul',
      added: const MoneyAdded(1500, 'USD'),
    ),
    entry(
      DateTime(2026, 10, 1),
      [_cash(5500), _fund(10200)],
      id: 'oct',
      added: const MoneyAdded(1500, 'USD'),
    ),
  ],
);

Future<void> openSavings(WidgetTester tester) async {
  await tester.tap(find.text('Breakdown').first);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.textContaining('doesn’t know your income'),
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

Finder inSection(Finder f) =>
    find.descendant(of: find.byType(SavingsSection), matching: f);

void main() {
  testWidgets('breakdown shows saving per month, money added and growth', (
    tester,
  ) async {
    await pumpApp(tester, data: savingsSample());
    await openSavings(tester);
    expect(find.text('Saving and growth'), findsOneWidget);
    expect(find.text('From 1 Jan 2026 to 1 Oct 2026, in USD.'), findsWidgets);
    // $4,500 over 273 days is about $502 a month.
    expect(inSection(find.text(r'$502')), findsOneWidget);
    expect(inSection(find.text(r'+$4,500')), findsOneWidget);
    expect(inSection(find.text(r'+$1,200')), findsOneWidget);
    expect(inSection(find.text(r'+$5,700')), findsOneWidget);
    final percent =
        ((1 + 600 / 10750) * (1 - 300 / 12850) * (1 + 900 / 14050) - 1) * 100;
    expect(inSection(find.text(formatPercent(percent))), findsOneWidget);
    expect(inSection(find.textContaining('Covers')), findsNothing);
  });

  testWidgets('nothing new without money added', (tester) async {
    await pumpApp(tester, data: sample());
    await tester.tap(find.text('Breakdown').first);
    await tester.pumpAndSettle();
    expect(find.text('Saving and growth'), findsNothing);
    // And no column for it in the entries table.
    await tester.tap(find.text('Log').first);
    await tester.pumpAndSettle();
    expect(find.text('Money added'), findsNothing);
  });

  testWidgets('says when only some changes have money added', (tester) async {
    await pumpApp(tester, data: savingsSample(skipApril: true));
    await openSavings(tester);
    expect(
      inSection(
        find.text(
          'Covers 2 of 3 changes from one entry to the next. The others have no money added.',
        ),
      ),
      findsOneWidget,
    );
    expect(
      inSection(find.text('From 1 Apr 2026 to 1 Oct 2026, in USD.')),
      findsOneWidget,
    );
    expect(inSection(find.text(r'+$3,000')), findsOneWidget);
  });

  testWidgets('a range without money added says so', (tester) async {
    final data = savingsSample();
    // Only the January to April change has money added, and the range
    // starts in June.
    await pumpApp(
      tester,
      data: data.copyWith(
        entries: [
          for (final e in data.entries)
            e.id == 'apr' ? e : e.copyWith(clearAdded: true),
        ],
      ),
    );
    await tester.tap(find.text('Breakdown').first);
    await tester.pumpAndSettle();
    final sixMonths = inSection(find.text('6 months'));
    await tester.ensureVisible(sixMonths);
    await tester.pumpAndSettle();
    await tester.tap(sixMonths);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No change from one entry to the next in this range has money added yet.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('hidden amounts hide the section\'s amounts and percentage', (
    tester,
  ) async {
    await pumpApp(tester, data: savingsSample());
    await openSavings(tester);
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(inSection(find.textContaining(r'$')), findsNothing);
    expect(inSection(find.textContaining('%')), findsNothing);
    expect(inSection(find.text(mask)), findsWidgets);
  });

  testWidgets('each line is read as its label and value', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, data: savingsSample());
    await openSavings(tester);
    expect(find.bySemanticsLabel('Money you added\n+\$4,500'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Saving per month\n\$502\non average')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('history and the entries table show money added', (tester) async {
    await pumpApp(tester, data: savingsSample());
    expect(find.text('Money added'), findsOneWidget);
    expect(find.text(r'+$1,500'), findsNWidgets(3));
  });

  testWidgets('phone history lists money added with the items', (tester) async {
    await pumpApp(tester, data: savingsSample(), size: const Size(400, 860));
    await openHistory(tester);
    expect(find.text('2 items · +\$1,500 added'), findsNWidgets(3));
    expect(find.text('2 items'), findsOneWidget);
  });

  testWidgets('phone with large text: the section fits', (tester) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = makeState(data: savingsSample());
    await state.init();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: PageBody(children: [SavingsSection()])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saving per month'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('import reads money added from its column', (tester) async {
    final state = await pumpApp(tester, data: savingsSample());
    final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ImportPage(
            table: ImportTable(
              ['Date', 'Item', 'Value', 'Money added', 'Money added currency'],
              [
                ['2026-11-01', 'Cash', '7000', '1500', 'USD'],
                ['2026-11-01', 'Fund', '11000', '', ''],
                ['2026-12-01', 'Cash', '7100', '', ''],
              ],
            ),
            fileName: 'sheet.csv',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The field's label, and the column it was matched to.
    expect(find.text('Money added currency'), findsNWidgets(2));
    expect(find.text('One entry has money added.'), findsOneWidget);
    await tester.ensureVisible(find.text('Import 3 rows'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import 3 rows'));
    await tester.pumpAndSettle();
    expect(state.entries.length, 6);
    final added = {for (final e in state.entries) e.date: e.added};
    expect(added[DateTime(2026, 11, 1)], const MoneyAdded(1500, 'USD'));
    expect(added[DateTime(2026, 12, 1)], isNull);
  });

  testWidgets('import asks for money added only when it is in the file', (
    tester,
  ) async {
    await pumpApp(tester, data: savingsSample());
    final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ImportPage(
            table: ImportTable(
              ['Date', 'Item', 'Value'],
              [
                ['2026-11-01', 'Cash', '7000'],
              ],
            ),
            fileName: 'sheet.csv',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Money added'), findsOneWidget);
    expect(find.text('Money added currency'), findsNothing);
    expect(find.textContaining('has money added'), findsNothing);
  });
}
