// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/backup.dart';
import 'package:worthly/src/device.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';
import 'package:worthly/src/ui/app.dart';

import 'helpers.dart';

const phone = Size(400, 860);

AppData _data({Settings? settings}) => AppData(
  settings: settings ?? const Settings(homeCurrency: 'USD'),
  changedAt: DateTime(2026, 12, 10),
  entries: [
    entry(DateTime(2026, 12, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 2500),
    ], id: 'a'),
  ],
);

Future<AppState> _pump(
  WidgetTester tester, {
  AppData? data,
  Size size = phone,
  FakeDevice? device,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = AppState(
    storage: MemoryStorage(data ?? _data()),
    rates: RateSource(client: fakeRates()),
    device: device ?? FakeDevice(),
    clock: () => DateTime(2026, 12, 14, 10, 5),
  );
  await state.init();
  await tester.pumpWidget(WorthlyApp(state: state));
  await tester.pumpAndSettle();
  return state;
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.text('Settings').last);
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('check a backup file without changing anything', (tester) async {
    final device = FakeDevice();
    final state = await _pump(tester, device: device);
    device.nextPick = PickedFile(
      'worthly-backup-2026-12-14.json',
      encodePlain(state.data),
    );
    await _openSettings(tester);
    await _scrollTo(tester, find.text('Check a backup file'));
    await tester.tap(find.text('Check a backup file'));
    await tester.pumpAndSettle();
    expect(find.text('This backup can be restored'), findsOneWidget);
    expect(find.text('The same as your data now.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // An older backup: one entry here is missing from it.
    device.nextPick = PickedFile(
      'old.json',
      encodePlain(state.data.copyWith(entries: const [])),
    );
    await tester.tap(find.text('Check a backup file'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('It lacks the entry for 1 Dec 2026'),
      findsOneWidget,
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    device.nextPick = PickedFile('x.json', Uint8List.fromList([1, 2, 3]));
    await tester.tap(find.text('Check a backup file'));
    await tester.pumpAndSettle();
    expect(find.text('This is not an Worthly backup.'), findsOneWidget);
    expect(state.entries, hasLength(1));
  });

  testWidgets('a backup saved by hand is checked first', (tester) async {
    final device = FakeDevice();
    final state = await _pump(
      tester,
      device: device,
      data: _data(
        settings: const Settings(homeCurrency: 'USD', passwordBackups: false),
      ),
    );
    await _openSettings(tester);
    await _scrollTo(tester, find.text('Save a backup file'));
    await tester.tap(find.text('Save a backup file'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Backup saved and checked.'), findsOneWidget);
    final saved = device.saved.values.single;
    expect(await checkBackup(saved, state.data), isNull);
  });
}
