// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

// Every screen at 130% and 200% text size, on a phone and a computer, scrolled
// to the end: nothing may overflow.
//
// The test font, Ahem, draws every letter as a square, so it is much wider
// than real text. The test loads Roboto from the Flutter SDK instead, so the
// widths are close to what people see. Without the SDK's fonts it is skipped.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/ui/app.dart';
import 'package:worthly/src/ui/entry_page.dart';
import 'package:worthly/src/ui/import_page.dart';
import 'package:worthly/src/ui/log_page.dart';
import 'package:worthly/src/ui/widgets.dart';
import 'package:worthly/src/calc.dart';

import 'helpers.dart';

/// Long Indian amounts, a foreign currency and a debt: the widest case.
AppData largeSample() => AppData(
  settings: const Settings(homeCurrency: 'INR'),
  entries: [
    entry(DateTime(2026, 10, 1), const [
      Item(name: 'HDFC PPF account', currency: 'INR', value: 2500000),
      Item(name: 'Savings', currency: 'EUR', value: 100000),
    ], id: 'a'),
    entry(
      DateTime(2026, 11, 1),
      [
        const Item(name: 'HDFC PPF account', currency: 'INR', value: 2750000),
        const Item(name: 'Savings', currency: 'EUR', value: 120000),
        const Item(
          name: 'Home loan',
          currency: 'INR',
          value: 4500000,
          type: AssetClass.loan,
        ),
        // Gold by weight, with its weight and price fields.
        Item.held(
          name: 'Gold bangles',
          currency: 'INR',
          holding: const Holding(
            quantity: 125.75,
            unit: QuantityUnit.tola,
            price: 112345.5,
          ),
          type: AssetClass.metals,
        ),
      ],
      rates: usdBase(eur: 1.10),
      id: 'b',
      added: const MoneyAdded(-1250000, 'INR'),
    ),
  ],
);

final _fonts = Platform.environment['FLUTTER_ROOT'] == null
    ? null
    : '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';

bool get _haveFonts =>
    _fonts != null && File('$_fonts/Roboto-Regular.ttf').existsSync();

Future<void> _loadFonts() async {
  if (!_haveFonts) return;
  ByteData bytes(String file) =>
      ByteData.sublistView(File('$_fonts/$file').readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(Future.value(bytes('Roboto-$w.ttf')));
  }
  await roboto.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(bytes('MaterialIcons-Regular.otf')))).load();
}

void main() {
  setUpAll(_loadFonts);

  for (final scale in [1.3, 2.0]) {
    for (final (device, size) in [
      ('phone', const Size(360, 780)),
      ('computer', const Size(1280, 860)),
    ]) {
      testWidgets(
        'nothing overflows at ${(scale * 100).round()}% on a $device',
        (tester) async {
          final problems = <String>[];
          var screen = 'Log';
          final old = FlutterError.onError;
          FlutterError.onError = (d) => problems.add(
            '$screen: ${d.exceptionAsString().split('\n').first}',
          );
          addTearDown(() => FlutterError.onError = old);
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);

          final state = makeState(data: largeSample());
          await state.init();
          await tester.pumpWidget(WorthlyApp(state: state));
          await tester.pumpAndSettle();
          final nav = Navigator.of(tester.element(find.byType(Scaffold).first));

          // Scrolls the page's main list to the end, a screen at a time, so
          // everything on it is laid out.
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

          Future<void> visit(String name, Widget page) async {
            screen = name;
            unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => page)));
            await tester.pumpAndSettle();
            await scrollToEnd();
            nav.pop();
            await tester.pumpAndSettle();
          }

          await scrollToEnd();
          await visit('New entry', const EntryPage());
          await visit('Edit entry', EntryPage(existing: state.entries.last));
          await visit('History', const HistoryPage());
          await visit(
            'Import',
            ImportPage(
              table: ImportTable(
                ['Date', 'Item name', 'Amount', 'Currency code', 'Money added'],
                [
                  ['2026-01-01', 'Cash', '1', 'INR', '5000'],
                ],
              ),
              fileName: 'savings.xlsx',
            ),
          );
          for (final tab in ['Breakdown', 'Settings']) {
            screen = tab;
            await tester.tap(find.text(tab).last);
            await tester.pumpAndSettle();
            await scrollToEnd();
          }

          expect(problems, isEmpty);
        },
        skip: !_haveFonts,
      );
    }
  }

  group('large text layout', () {
    Future<AppState> open(WidgetTester tester, Size size, double scale) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final state = makeState(data: largeSample());
      await state.init();
      await tester.pumpWidget(WorthlyApp(state: state));
      await tester.pumpAndSettle();
      return state;
    }

    testWidgets('stat cards are 2 by 2 when four would be too narrow', (
      tester,
    ) async {
      await open(tester, const Size(1280, 860), 1.0);
      double top(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(top('From exchange rates'), top('Since last entry'));

      await open(tester, const Size(1280, 860), 1.3);
      expect(top('From your balances'), greaterThan(top('Since last entry')));
      expect(top('From exchange rates'), top('From your balances'));
    });

    testWidgets('on a phone at 200%, the range is a menu and Delete an icon', (
      tester,
    ) async {
      final state = await open(tester, const Size(360, 780), 2.0);
      expect(find.byType(SegmentedButton<ChartRange>), findsNothing);
      expect(find.byType(RangePicker), findsOneWidget);
      await tester.ensureVisible(find.byType(RangePicker));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 year'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All').last);
      await tester.pumpAndSettle();
      expect(find.text('All'), findsOneWidget);

      final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => EntryPage(existing: state.entries.last),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete entry'), findsNothing);
      expect(find.byTooltip('Delete entry'), findsOneWidget);
    });
  });
}
