// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:io';

import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/device.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/live_prices.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';
import 'package:worthly/src/ui/app.dart';
import 'package:worthly/src/updates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'update_fakes.dart';

Future<AppState> pumpApp(
  WidgetTester tester, {
  AppData? data,
  bool failRates = false,
  Size size = const Size(1280, 860),
  FakeDevice? device,
  Updater? updates,
  PriceSource? prices,
  PriceKeyStore? priceKeys,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = makeState(
    data: data,
    failRates: failRates,
    device: device,
    updates: updates,
    prices: prices,
    priceKeys: priceKeys,
  );
  await state.init();
  await tester.pumpWidget(WorthlyApp(state: state));
  await tester.pumpAndSettle();
  return state;
}

AppData sample() => AppData(
  settings: const Settings(homeCurrency: 'USD'),
  entries: [
    entry(DateTime(2026, 10, 1), const [
      Item(name: 'Cash', currency: 'USD', value: 1000),
      Item(name: 'Savings', currency: 'EUR', value: 1000),
    ], id: 'a'),
    entry(
      DateTime(2026, 11, 1),
      const [
        Item(name: 'Cash', currency: 'USD', value: 1100),
        Item(name: 'Savings', currency: 'EUR', value: 1000),
        Item(name: 'Card', currency: 'USD', value: 200, type: AssetClass.card),
      ],
      rates: usdBase(eur: 1.10),
      id: 'b',
    ),
  ],
);

/// Opens the first entry in the computer's table of entries, scrolling the
/// Log to it first.
Future<void> editFirstEntry(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Edit').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit').first);
}

/// Opens the phone's History page, scrolling the Log first so the button
/// isn't under the New entry button.
Future<void> openHistory(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('See all'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('welcome, first entry, then the log shows the total', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    expect(find.text('Track your net worth'), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('No entries yet'), findsOneWidget);

    await tester.tap(find.text('Add first entry'));
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Cash');
    await tester.enterText(find.widgetWithText(TextField, '0'), '1500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save entry'));
    await tester.pumpAndSettle();

    expect(state.entries.single.items.single.value, 1500);
    expect(find.text('Log'), findsWidgets);
    expect(find.text(r'$1,500'), findsWidgets);
  });

  testWidgets('log shows the change split and hides amounts', (tester) async {
    await pumpApp(tester, data: sample());
    // 1100 + 1100 - 200 = 2000 now; 1000 + 1080 = 2080 before.
    expect(find.text(r'$2,000'), findsWidgets);
    // Each change is also a share of the 2080 it started from.
    expect(find.text('−\$80 (−3.8%)'), findsWidgets);
    // Balances: +100 cash, -200 card; rates: +20 on the euros.
    expect(find.text('−\$100 (−4.8%)'), findsWidgets);
    expect(find.text(r'+$20 (+1.0%)'), findsWidgets);

    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(find.text(r'$2,000'), findsNothing);
    expect(find.text(mask), findsWidgets);
    expect(find.textContaining('%)'), findsNothing);
  });

  testWidgets('the chart shows the change over its range', (tester) async {
    final data = sample();
    await pumpApp(
      tester,
      data: AppData(
        settings: data.settings,
        entries: [
          // Before the one-year range, so left out until All is picked.
          entry(DateTime(2025, 6, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 1000),
          ], id: 'old'),
          ...data.entries,
        ],
      ),
    );
    // 2080 on 1 Oct 2026 to 2000 now.
    expect(find.text('since 1 Oct 2026'), findsOneWidget);
    expect(find.text('−\$80 (−3.8%)'), findsWidgets);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    // 1000 on 1 Jun 2025 to 2000 now.
    expect(find.text('since 1 Jun 2025'), findsOneWidget);
    expect(find.text(r'+$1,000 (+100%)'), findsOneWidget);
  });

  testWidgets('the entry screen shows the change as a percentage', (
    tester,
  ) async {
    await pumpApp(tester, data: sample());
    // The newest entry comes first in the table.
    await editFirstEntry(tester);
    await tester.pumpAndSettle();
    expect(find.text('Since 1 Oct 2026'), findsOneWidget);
    expect(find.text('−\$80 (−3.8%)'), findsOneWidget);
    expect(find.text('−\$100 (−4.8%)'), findsOneWidget);
    expect(find.text(r'+$20 (+1.0%)'), findsOneWidget);
    // Cash went from 1000 to 1100.
    expect(find.text(r'+$100'), findsOneWidget);
    expect(find.text('+10.0%'), findsOneWidget);
  });

  testWidgets('no percentage for a change that rounds to nothing', (
    tester,
  ) async {
    await pumpApp(
      tester,
      data: AppData(
        settings: const Settings(homeCurrency: 'USD'),
        entries: [
          entry(DateTime(2026, 10, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 1000),
          ], id: 'a'),
          entry(DateTime(2026, 11, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 1100),
          ], id: 'b'),
        ],
      ),
    );
    expect(find.text(r'+$100 (+10.0%)'), findsWidgets);
    // Rates didn't move.
    expect(find.text(r'$0'), findsOneWidget);
    expect(find.textContaining('(0.0%)'), findsNothing);
  });

  testWidgets('no percentage when net worth started at zero or below', (
    tester,
  ) async {
    await pumpApp(
      tester,
      data: AppData(
        settings: const Settings(homeCurrency: 'USD'),
        entries: [
          entry(DateTime(2026, 10, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 500),
            Item(name: 'Loan', currency: 'USD', value: 1000, owed: true),
          ], id: 'a'),
          entry(DateTime(2026, 11, 1), const [
            Item(name: 'Cash', currency: 'USD', value: 800),
            Item(name: 'Loan', currency: 'USD', value: 900, owed: true),
          ], id: 'b'),
        ],
      ),
    );
    // From −500 to −100.
    expect(find.text(r'+$400'), findsWidgets);
    expect(find.textContaining('%)'), findsNothing);

    await editFirstEntry(tester);
    await tester.pumpAndSettle();
    // The total, all of it from balances.
    expect(find.text(r'+$400'), findsNWidgets(2));
    expect(find.textContaining('%)'), findsNothing);
    // Cash, an asset, grew by 60%. The loan shrank by $100, with no
    // percentage.
    expect(find.text(r'+$300'), findsOneWidget);
    expect(find.text('+60.0%'), findsOneWidget);
    expect(find.text(r'+$100'), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);
  });

  testWidgets('deleting an entry asks first', (tester) async {
    final state = await pumpApp(tester, data: sample());
    await editFirstEntry(tester);
    await tester.pumpAndSettle();
    expect(find.text('Edit entry'), findsOneWidget);
    await tester.tap(find.text('Delete entry'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this entry?'), findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(state.entries.length, 2);

    await tester.tap(find.text('Delete entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(state.entries.length, 1);
    expect(state.entries.single.id, 'a');
  });

  testWidgets('without rates the entry can still be saved', (tester) async {
    final state = await pumpApp(tester, data: sample(), failRates: true);
    // The monthly reminder also offers a New entry button.
    expect(find.textContaining('over a month'), findsOneWidget);
    await tester.tap(find.text('New entry').first);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not fetch rates. Type them, or try again.'),
      findsOneWidget,
    );
    expect(find.text('Save, add rates later'), findsOneWidget);
    await tester.tap(find.text('Save, add rates later'));
    await tester.pumpAndSettle();
    expect(state.entries.length, 3);
    expect(state.entriesMissingRates.length, 1);
    expect(find.textContaining('has no rates yet'), findsOneWidget);
  });

  testWidgets('phone layout: bottom tabs, breakdown and settings', (
    tester,
  ) async {
    await pumpApp(tester, data: sample(), size: const Size(400, 860));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('See all 2 entries'), findsOneWidget);
    // Since the last entry, and over the chart's range.
    expect(find.text('−\$80 (−3.8%)'), findsNWidgets(2));

    await openHistory(tester);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('−\$80 (−3.8%)'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Breakdown').last);
    await tester.pumpAndSettle();
    expect(find.text('Net in each currency'), findsOneWidget);
    expect(find.textContaining('A 1% move in the euro'), findsOneWidget);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Home currency'), findsWidgets);
  });

  testWidgets('breakdown shows totals by type', (tester) async {
    await pumpApp(tester, data: sample());
    await tester.tap(find.text('Breakdown').first);
    await tester.pumpAndSettle();
    expect(find.text('By type'), findsOneWidget);
    // Cash and Savings are both "Other assets" from before types existed.
    // Each type is listed again under Growth by type.
    expect(find.text('Other assets'), findsNWidgets(2));
    expect(find.text('100% of what you own · 2 items'), findsOneWidget);
    expect(find.text('Credit cards'), findsNWidgets(2));
    expect(find.text('100% of what you owe · 1 item'), findsOneWidget);
  });

  testWidgets('picking a debt type on desktop subtracts the item', (
    tester,
  ) async {
    final state = await pumpApp(tester, data: sample());
    await editFirstEntry(tester);
    await tester.pumpAndSettle();
    // The rows are Cash, Savings and Card; change Cash to a loan.
    await tester.tap(find.text('Other assets').first);
    await tester.pumpAndSettle();
    expect(find.text('You owe'), findsWidgets);
    await tester.tap(find.text('Loans').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final cash = state.entries.last.items.firstWhere((i) => i.name == 'Cash');
    expect(cash.type, AssetClass.loan);
    expect(cash.owed, isTrue);
  });

  testWidgets('picking an account type on the phone sets its type', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      data: sample(),
      size: const Size(400, 860),
    );
    await openHistory(tester);
    // The newest entry has Cash, Savings and Card.
    await tester.tap(find.text('3 items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Savings').first);
    await tester.pumpAndSettle();
    expect(find.text('Edit item'), findsOneWidget);
    await tester.tap(find.text('Other assets').last);
    await tester.pumpAndSettle();
    // The menu builds its rows lazily, so scroll to the US account types.
    await tester.scrollUntilVisible(
      find.text('Roth IRA'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Roth IRA').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Counts as Retirement.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Roth IRA'), findsWidgets);
    await tester.ensureVisible(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final item = state.entries.last.items.firstWhere(
      (i) => i.name == 'Savings',
    );
    expect(item.kind?.id, 'us-roth-ira');
    expect(item.type, AssetClass.retirement);
  });

  testWidgets('settings exports Excel and CSV files', (tester) async {
    final state = await pumpApp(tester, data: sample());
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    for (final label in ['Export as Excel (.xlsx)', 'Export as CSV']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    final device = state.device as FakeDevice;
    expect(device.saved.keys.map((k) => k.split('.').last).toSet(), {
      'xlsx',
      'csv',
    });
    // Each file holds its own format, with the same rows.
    final xlsx = device.saved.entries.firstWhere((e) => e.key.endsWith('xlsx'));
    final csv = device.saved.entries.firstWhere((e) => e.key.endsWith('csv'));
    final fromXlsx = readTable(xlsx.key, xlsx.value);
    final fromCsv = readTable(csv.key, csv.value);
    expect(fromXlsx.headers.first, 'Date');
    expect(fromCsv.headers.first, 'Date');
    expect(fromXlsx.rows.length, fromCsv.rows.length);
    expect(fromXlsx.rows, isNotEmpty);
    expect(xlsx.value.take(2), [0x50, 0x4B]); // a zip file
    expect(csv.value.take(3), [0xEF, 0xBB, 0xBF]); // UTF-8 text
  });

  testWidgets('a failed save says so', (tester) async {
    final state = await pumpApp(tester, data: sample());
    (state.device as FakeDevice).saveError = Exception('disk full');
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Export as Excel (.xlsx)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export as Excel (.xlsx)'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save worthly-"), findsOneWidget);
    expect(find.text('Saved the Excel file.'), findsNothing);
  });

  testWidgets('the lock is refused on a device with no screen lock', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      data: sample(),
      device: FakeDevice(unlockResult: UnlockResult.noScreenLock),
    );
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Opens only with your fingerprint, face or device PIN. Needs a '
        'screen lock on this device.',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Lock the app'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lock the app'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This device has no screen lock, so the lock was not turned on. '
        'Set up a screen lock first.',
      ),
      findsOneWidget,
    );
    expect(state.settings.lockApp, isFalse);
  });

  testWidgets('a device that lost its screen lock stays locked', (
    tester,
  ) async {
    final device = FakeDevice(unlockResult: UnlockResult.noScreenLock);
    final state = await pumpApp(
      tester,
      data: sample().copyWith(
        settings: const Settings(homeCurrency: 'USD', lockApp: true),
      ),
      device: device,
    );
    expect(state.locked, isTrue);
    expect(find.textContaining('no screen lock right now'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Cash'), findsNothing);

    // Trying again with still no screen lock keeps it locked.
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(state.locked, isTrue);

    // Coming back from the device settings with a screen lock set up
    // tries again by itself.
    device.unlockResult = UnlockResult.unlocked;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(state.locked, isFalse);
    expect(state.settings.lockApp, isTrue);
    expect(state.entries, hasLength(2));
  });

  testWidgets('the lock screen names Windows Hello on Windows', (tester) async {
    await pumpApp(
      tester,
      data: sample().copyWith(
        settings: const Settings(homeCurrency: 'USD', lockApp: true),
      ),
      device: FakeDevice(unlockResult: UnlockResult.noScreenLock),
    );
    expect(find.textContaining('Set up Windows Hello in'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('dark mode renders', (tester) async {
    await pumpApp(
      tester,
      data: sample().copyWith(
        settings: const Settings(
          homeCurrency: 'INR',
          appearance: Appearance.dark,
        ),
      ),
    );
    expect(find.textContaining('₹'), findsWidgets);
  });

  group('updates', () {
    // The download folder doesn't exist, so cleaning up touches no files.
    Updater updater(FakeInstaller installer, UpdatePlatform platform) =>
        Updater(
          source: ReleaseSource(client: fakeGitHub()),
          installer: installer,
          current: '1.1.0',
          platform: platform,
        );
    // On mobile data, so nothing downloads ahead.
    FakeInstaller installer() =>
        FakeInstaller(Directory('${Directory.systemTemp.path}/worthly-none'))
          ..metered = true;

    // The overlay's progress bar can move forever, so this pumps enough
    // frames for a page to open or close instead of waiting to settle.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> notNow(WidgetTester tester) async {
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
    }

    testWidgets('the log says when a new version is out', (tester) async {
      final i = installer();
      await pumpApp(
        tester,
        data: sample(),
        updates: updater(i, UpdatePlatform.linux),
      );
      expect(find.text('Worthly 1.2.0 is out.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing, reason: 'no pop-up');

      await tester.tap(find.text("See what's new"));
      await tester.pumpAndSettle();
      expect(find.text('Worthly 1.2.0 is out'), findsOneWidget);
      expect(find.text('A thing.'), findsOneWidget);
      expect(
        find.text('You have 1.1.0. It came out on 20 Dec 2026.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Download from GitHub'));
      await tester.pumpAndSettle();
      expect(i.opened.single.path, endsWith('/tag/v1.2.0'));

      await tester.tap(find.byTooltip('Hide until Worthly opens again'));
      await tester.pumpAndSettle();
      expect(find.text('Worthly 1.2.0 is out.'), findsNothing);
    });

    testWidgets('asks in a pop-up, then pauses the app while downloading', (
      tester,
    ) async {
      const mb = 1024 * 1024;
      final bytes = List<int>.filled(2 * mb, 7);
      final apk = StreamController<List<int>>();
      final dir = Directory(
        '${Directory.systemTemp.path}/worthly-ui-${DateTime.now().microsecondsSinceEpoch}',
      );
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final u = Updater(
        source: ReleaseSource(client: slowGitHub(apk, bytes: bytes)),
        installer: FakeInstaller(dir)..metered = true,
        current: '1.1.0',
        platform: UpdatePlatform.android,
      );
      await pumpApp(tester, data: sample(), updates: u);
      expect(find.text('Install Worthly 1.2.0?'), findsOneWidget);
      expect(
        find.text(
          'It downloads 2.0 MB first. Worthly pauses while it installs. '
          'Your data stays.',
        ),
        findsOneWidget,
      );

      // The download writes a real file, so it runs outside the fake clock.
      await tester.runAsync(() async {
        await tester.tap(find.text('Install'));
        apk.add(bytes.sublist(0, mb));
        while (u.progress == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      await settle(tester);
      expect(find.text('Install Worthly 1.2.0?'), findsNothing);
      expect(find.text('Updating to Worthly 1.2.0'), findsOneWidget);
      expect(find.text('Downloading, 1.0 MB of 2.0 MB (50%)'), findsOneWidget);

      // Back doesn't leave it, and the app underneath can't be reached.
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Updating to Worthly 1.2.0'), findsOneWidget);
      expect(find.text('Settings'), findsNothing);

      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Updating to Worthly 1.2.0'), findsNothing);
      expect(u.status, UpdateStatus.available);
      expect(find.text('Worthly 1.2.0 is out.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing, reason: 'asked once');

      await tester.runAsync(() async {
        apk.add(bytes.sublist(mb));
        unawaited(apk.close());
        while (dir.existsSync() &&
            dir.listSync(recursive: true).whereType<File>().isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
    });

    testWidgets('a downloaded update installs from the pop-up', (tester) async {
      final dir = Directory.systemTemp.createTempSync('worthly-ready');
      addTearDown(() => dir.deleteSync(recursive: true));
      final apk = File('${dir.path}/worthly-v1.2.0-android.apk')
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      final i = FakeInstaller(dir)..metered = true;
      final u = updater(i, UpdatePlatform.android);
      // Reading the saved file is real work, outside the fake clock.
      await tester.runAsync(() async {
        await u.setDownloadAhead(true);
        await u.check();
      });
      await pumpApp(tester, data: sample(), updates: u);
      expect(find.text('Worthly 1.2.0 is ready to install.'), findsOneWidget);
      expect(
        find.text(
          'It is downloaded and checked. Worthly pauses while it '
          'installs. Your data stays.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Install'));
      await settle(tester);
      expect(i.installed.single, apk.path);
      expect(find.text('Installing Worthly 1.2.0'), findsOneWidget);
      expect(find.text('Close'), findsNothing);

      // Android normally closes the app by now. If not, Close appears.
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('Close'), findsOneWidget);

      i.report(InstallOutcome.storage);
      await tester.pump();
      expect(find.text('The update was not installed'), findsOneWidget);
      expect(
        find.text('There is not enough free space for the update.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await settle(tester);
      expect(find.text('The update was not installed'), findsNothing);
      expect(find.text('Worthly 1.2.0 is ready to install.'), findsNothing);
      expect(find.text('Worthly 1.2.0 is out.'), findsOneWidget);
    });

    testWidgets("cancelling Android's dialog closes the overlay", (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('worthly-ready');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/worthly-v1.2.0-android.apk')
          .writeAsBytesSync([1, 2, 3, 4, 5]);
      final i = FakeInstaller(dir)..metered = true;
      final u = updater(i, UpdatePlatform.android);
      await tester.runAsync(() async {
        await u.setDownloadAhead(true);
        await u.check();
      });
      await pumpApp(tester, data: sample(), updates: u);
      await tester.tap(find.text('Install'));
      await settle(tester);
      expect(find.text('Installing Worthly 1.2.0'), findsOneWidget);

      expect(
        find.text(
          "Confirm the update in Android's dialog. Worthly closes while it "
          'installs, and a notification says when it is done.',
        ),
        findsOneWidget,
      );

      // Android's dialog covers the app and goes away. If Android doesn't
      // report how it ended, Close appears soon after.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Close'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Close'), findsOneWidget);

      i.report(InstallOutcome.cancelled);
      await settle(tester);
      expect(find.text('Installing Worthly 1.2.0'), findsNothing);
      expect(u.message, 'The update was cancelled.');
    });

    testWidgets('settings can turn downloading ahead off', (tester) async {
      final i = installer();
      final state = await pumpApp(
        tester,
        data: sample(),
        updates: updater(i, UpdatePlatform.android),
      );
      await notNow(tester);
      expect(i.background, isTrue);
      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Download updates on Wi-Fi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download updates on Wi-Fi'));
      await tester.pumpAndSettle();
      expect(state.settings.downloadUpdates, isFalse);
      expect(i.background, isFalse);

      await tester.ensureVisible(find.text('Check for updates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      final tile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Download updates on Wi-Fi'),
      );
      expect(tile.onChanged, isNull, reason: 'needs the check on');
      expect(tile.value, isFalse);
    });

    testWidgets('no download setting on a computer', (tester) async {
      await pumpApp(
        tester,
        data: sample(),
        updates: updater(installer(), UpdatePlatform.linux),
      );
      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();
      expect(find.text('Check for updates'), findsOneWidget);
      expect(find.text('Download updates on Wi-Fi'), findsNothing);
    });

    testWidgets('settings can turn the check off', (tester) async {
      final state = await pumpApp(
        tester,
        data: sample(),
        updates: updater(installer(), UpdatePlatform.android),
      );
      await notNow(tester);
      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Check for updates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(state.settings.checkForUpdates, isFalse);
      expect(state.updates!.release, isNull);
      expect(find.text('Check now'), findsOneWidget);

      await tester.ensureVisible(find.text('Check now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();
      expect(find.text('See update'), findsOneWidget);
    });

    testWidgets('no update settings when the build has no updater', (
      tester,
    ) async {
      await pumpApp(tester, data: sample());
      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();
      expect(find.text('Check for updates'), findsNothing);
    });
  });
}
