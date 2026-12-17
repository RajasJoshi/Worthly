// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';
import 'package:worthly/src/ui/app.dart';
import 'package:worthly/src/ui/yearly_page.dart';

import 'helpers.dart';
import 'widget_test.dart' show pumpApp;

/// Three years in dollars. 2024: cash from $1,000 to $1,500. 2025: euro
/// shares bought at 1.08, the euro up to 1.20 and a car loan, ending at
/// $2,700. 2026: $100 off the loan.
AppData yearsSample({String home = 'USD'}) => AppData(
  settings: Settings(homeCurrency: home),
  entries: [
    entry(DateTime(2024, 3, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1000, type: AssetClass.cash),
    ], id: 'mar24'),
    entry(DateTime(2024, 11, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1500, type: AssetClass.cash),
    ], id: 'nov24'),
    entry(DateTime(2025, 6, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1500, type: AssetClass.cash),
      Item(
        name: 'Shares',
        currency: 'EUR',
        value: 1000,
        type: AssetClass.stocks,
      ),
    ], id: 'jun25'),
    entry(
      DateTime(2025, 12, 20),
      const [
        Item(name: 'Cash', currency: 'USD', value: 2000, type: AssetClass.cash),
        Item(
          name: 'Shares',
          currency: 'EUR',
          value: 1000,
          type: AssetClass.stocks,
        ),
        Item(
          name: 'Car loan',
          currency: 'USD',
          value: 500,
          type: AssetClass.loan,
        ),
      ],
      rates: usdBase(eur: 1.20),
      id: 'dec25',
    ),
    entry(
      DateTime(2026, 2, 1),
      const [
        Item(name: 'Cash', currency: 'USD', value: 2000, type: AssetClass.cash),
        Item(
          name: 'Shares',
          currency: 'EUR',
          value: 1000,
          type: AssetClass.stocks,
        ),
        Item(
          name: 'Car loan',
          currency: 'USD',
          value: 400,
          type: AssetClass.loan,
        ),
      ],
      rates: usdBase(eur: 1.20),
      id: 'feb26',
    ),
  ],
);

Future<void> showYears(WidgetTester tester) async {
  await tester.tap(find.text('Breakdown').first);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('2024'),
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

Future<void> openYear(WidgetTester tester, String title) async {
  await showYears(tester);
  await tester.ensureVisible(find.text(title));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Breakdown lists each year, newest first', (tester) async {
    await pumpApp(tester, data: yearsSample());
    await showYears(tester);
    expect(find.text('Year by year'), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('2026 so far'), lessThan(top('2025')));
    expect(top('2025'), lessThan(top('2024')));
    // 2025 ended at $2,700, up $1,200 from $1,500.
    expect(find.text(r'+$1,200 (+80.0%)'), findsOneWidget);
    expect(find.text(r'+$500 (+50.0%)'), findsOneWidget);
  });

  testWidgets('a year opens its report', (tester) async {
    await pumpApp(tester, data: yearsSample());
    await openYear(tester, '2025');
    expect(find.byType(YearReportPage), findsOneWidget);
    expect(
      find.text(
        'From your last entry before 2025, on 1 Nov 2024, to your last '
        'entry of 2025, on 20 Dec 2025, in USD. 2 entries in 2025.',
      ),
      findsOneWidget,
    );
    expect(find.text('Start of year'), findsOneWidget);
    expect(find.text('End of year'), findsOneWidget);
    expect(find.text(r'$1,500'), findsOneWidget);
    expect(find.text(r'$2,700'), findsWidgets);
    expect(
      find.text(r'+$1,080 from balances · +$120 from exchange rates'),
      findsOneWidget,
    );
    expect(find.text('Growth by type'), findsOneWidget);
    expect(find.text('Car loan'), findsNothing);
    expect(find.text('Loans'), findsOneWidget);
    // The loan took $500 off net worth, with no percentage for a debt.
    expect(find.text('−\$500'), findsOneWidget);
    expect(find.textContaining('paying it down shows as a rise'), findsOne);
  });

  testWidgets('the first year is measured from its first entry', (
    tester,
  ) async {
    await pumpApp(tester, data: yearsSample());
    await openYear(tester, '2024');
    expect(
      find.textContaining('From your first entry, on 1 Mar 2024,'),
      findsOneWidget,
    );
    expect(find.text('First entry'), findsOneWidget);
  });

  testWidgets('the current year says so far and latest', (tester) async {
    await pumpApp(tester, data: yearsSample());
    await openYear(tester, '2026 so far');
    expect(find.text('2026 so far'), findsOneWidget);
    expect(find.text('Latest entry'), findsOneWidget);
    expect(
      find.textContaining('to your latest entry, on 1 Feb 2026'),
      findsOneWidget,
    );
    expect(find.text('1 entry in 2026.'), findsNothing);
    expect(find.textContaining('1 entry in 2026.'), findsOneWidget);
  });

  testWidgets('a single first entry has no change yet', (tester) async {
    final data = yearsSample();
    await pumpApp(
      tester,
      data: data.copyWith(entries: data.entries.take(1).toList()),
    );
    await tester.tap(find.text('Breakdown').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('One entry so far'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('2024'));
    await tester.pumpAndSettle();
    expect(find.text('Needs a second entry'), findsOneWidget);
    expect(
      find.text(
        'The change and growth by type show once 2024 has a second entry.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('hidden amounts stay hidden in the report', (tester) async {
    await pumpApp(tester, data: yearsSample());
    await openYear(tester, '2025');
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.textContaining('%)'), findsNothing);
    expect(find.text(mask), findsWidgets);
  });

  testWidgets('screen readers hear each year as one button', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, data: yearsSample());
    await showYears(tester);
    expect(
      tester.getSemantics(find.text('2025')),
      matchesSemantics(
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        onTapHint: 'open the report',
        label: '2025\n\$2,700\n+\$1,200 (+80.0%)',
      ),
    );
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp(r'^2025\nhidden\nhidden$')),
      findsOneWidget,
    );
    await tester.tap(find.text('2025'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show amounts'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp(r'^Net worth in 2025 chart, 3 entries')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the cards sit side by side on a computer', (tester) async {
    await pumpApp(tester, data: yearsSample());
    await openYear(tester, '2025');
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('End of year'), top('Start of year'));
    expect(top('Change'), top('Start of year'));
  });

  testWidgets('on a phone, start and end share a row', (tester) async {
    await pumpApp(tester, data: yearsSample(), size: const Size(390, 844));
    await openYear(tester, '2025');
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('End of year'), top('Start of year'));
    expect(top('Change'), greaterThan(top('Start of year')));
  });

  testWidgets('on a phone with large text, the cards stack', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, data: yearsSample(), size: const Size(390, 844));
    await openYear(tester, '2025');
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('End of year'), greaterThan(top('Start of year')));
    expect(top('Change'), greaterThan(top('End of year')));
  });

  group('large text', () {
    final fonts = Platform.environment['FLUTTER_ROOT'] == null
        ? null
        : '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final haveFonts =
        fonts != null && File('$fonts/Roboto-Regular.ttf').existsSync();

    // Roboto instead of the test font, whose square letters are far wider
    // than real text; see large_text_test.dart.
    setUpAll(() async {
      if (!haveFonts) return;
      ByteData bytes(String file) =>
          ByteData.sublistView(File('$fonts/$file').readAsBytesSync());
      final roboto = FontLoader('Roboto');
      for (final w in ['Regular', 'Medium', 'Bold']) {
        roboto.addFont(Future.value(bytes('Roboto-$w.ttf')));
      }
      await roboto.load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(Future.value(bytes('MaterialIcons-Regular.otf')))).load();
    });

    for (final scale in [1.3, 2.0]) {
      for (final (device, size) in [
        ('phone', const Size(360, 780)),
        ('computer', const Size(1280, 860)),
      ]) {
        testWidgets(
          'nothing overflows at ${(scale * 100).round()}% on a $device',
          (tester) async {
            final problems = <String>[];
            final old = FlutterError.onError;
            FlutterError.onError = (d) =>
                problems.add(d.exceptionAsString().split('\n').first);
            addTearDown(() => FlutterError.onError = old);
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(tester.platformDispatcher.clearAllTestValues);

            // Rupees in the Indian style make the widest amounts.
            final state = makeState(data: yearsSample(home: 'INR'));
            await state.init();
            await tester.pumpWidget(WorthlyApp(state: state));
            await tester.pumpAndSettle();
            final nav = Navigator.of(
              tester.element(find.byType(Scaffold).first),
            );

            Future<void> scrollToEnd() async {
              for (var i = 0; i < 20; i++) {
                final lists = tester
                    .stateList<ScrollableState>(find.byType(Scrollable))
                    .map((s) => s.position)
                    .where(
                      (p) => p.axis == Axis.vertical && p.maxScrollExtent > 0,
                    )
                    .toList();
                if (lists.isEmpty) return;
                final p = lists.reduce(
                  (a, b) => a.maxScrollExtent >= b.maxScrollExtent ? a : b,
                );
                if (p.pixels >= p.maxScrollExtent) return;
                p.jumpTo(
                  (p.pixels + p.viewportDimension * 0.8).clamp(
                    0,
                    p.maxScrollExtent,
                  ),
                );
                await tester.pumpAndSettle();
              }
            }

            await tester.tap(find.text('Breakdown').last);
            await tester.pumpAndSettle();
            await scrollToEnd();
            for (final year in [2024, 2025, 2026]) {
              unawaited(
                nav.push(
                  MaterialPageRoute<void>(
                    builder: (_) => YearReportPage(year: year),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              await scrollToEnd();
              nav.pop();
              await tester.pumpAndSettle();
            }
            expect(problems, isEmpty);
          },
          skip: !haveFonts,
        );
      }
    }
  });
}
