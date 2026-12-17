// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';

import 'helpers.dart';
import 'widget_test.dart' show pumpApp, sample;

/// Six entries 30 days apart, the last on 1 Dec 2026, from [start] going
/// up by [step] each time. A negative [start] is a debt.
AppData steady({double start = 1000, double step = 300}) => AppData(
  settings: const Settings(homeCurrency: 'USD'),
  entries: [
    for (var k = 0; k < 6; k++)
      entry(DateTime(2026, 7, 4 + 30 * k), [
        start >= 0
            ? Item(name: 'Cash', currency: 'USD', value: start + step * k)
            : Item(
                name: 'Loan',
                currency: 'USD',
                value: -(start + step * k),
                type: AssetClass.loan,
              ),
      ], id: 'e$k'),
  ],
);

final _fonts = Platform.environment['FLUTTER_ROOT'] == null
    ? null
    : '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';

bool get _haveFonts =>
    _fonts != null && File('$_fonts/Roboto-Regular.ttf').existsSync();

/// Roboto from the Flutter SDK, so text is about as wide as people see it.
/// The test font draws every letter as a square.
Future<void> _loadFonts() async {
  if (!_haveFonts) return;
  ByteData bytes(String file) =>
      ByteData.sublistView(File('$_fonts/$file').readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(Future.value(bytes('Roboto-$w.ttf')));
  }
  await roboto.load();
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('the log projects net worth and says what from', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, data: steady());
    // $2,500 on 1 Dec 2026, 10 a day, as far ahead as 150 days back.
    expect(
      find.text(r'If the trend holds: about $4,000 by 30 Apr 2027'),
      findsOneWidget,
    );
    expect(
      find.text(
        r'Trend: +$304 a month, a straight line fitted to 6 entries over '
        '5 months (dashed on the chart). A guide, not a promise.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'Dashed trend line to about \$4,000 on 30 Apr 2027\.$'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the projection follows the chart range', (tester) async {
    final data = steady();
    await pumpApp(
      tester,
      data: AppData(
        settings: data.settings,
        entries: [
          // Long before, and far lower: only All counts it.
          entry(DateTime(2024, 1, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 0),
          ], id: 'old'),
          ...data.entries,
        ],
      ),
    );
    expect(find.textContaining('fitted to 6 entries'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.textContaining('fitted to 7 entries over 2.9'), findsNothing);
    expect(find.textContaining('fitted to 7 entries over 3 years'), findsOne);
    // At most a year ahead.
    expect(find.textContaining('by 1 Dec 2027'), findsOneWidget);
  });

  testWidgets('a short history says what a projection needs', (tester) async {
    await pumpApp(tester, data: sample());
    expect(
      find.text(
        'A projection shows once the chart has 4 entries over 3 months. '
        'It has 2 entries over 31 days.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('If the trend holds'), findsNothing);
  });

  testWidgets('a debt being paid down projects below zero', (tester) async {
    await pumpApp(tester, data: steady(start: -10000));
    expect(
      find.text('If the trend holds: about −\$7,000 by 30 Apr 2027'),
      findsOneWidget,
    );
    expect(find.textContaining(r'Trend: +$304 a month'), findsOneWidget);
  });

  testWidgets('a level history says so', (tester) async {
    await pumpApp(tester, data: steady(step: 0));
    expect(
      find.textContaining('Trend: about level, a straight line'),
      findsOneWidget,
    );
  });

  testWidgets('hidden amounts hide the projection too', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, data: steady());
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$4,000'), findsNothing);
    expect(find.textContaining(r'$304'), findsNothing);
    expect(
      find.text('If the trend holds: about $mask by 30 Apr 2027'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'If the trend holds: about hidden by 30 Apr 2027'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'Dashed trend line to about hidden on 30 Apr 2027\.$'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('nothing overflows on a phone at 200% text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(
      tester,
      data: AppData(
        settings: const Settings(homeCurrency: 'INR'),
        entries: [
          for (var k = 0; k < 6; k++)
            entry(DateTime(2026, 7, 4 + 30 * k), [
              Item(
                name: 'PPF',
                currency: 'INR',
                value: 25000000.0 + 2500000 * k,
              ),
            ], id: 'e$k'),
        ],
      ),
      size: const Size(360, 780),
    );
    await tester.dragUntilVisible(
      find.textContaining('A guide, not a promise.'),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('If the trend holds'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !_haveFonts);
}
