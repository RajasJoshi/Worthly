// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/auto_backup.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';
import 'package:worthly/src/ui/app.dart';
import 'package:worthly/src/ui/backup_ui.dart';

import 'helpers.dart';

const phone = Size(400, 860);
const computer = Size(1280, 860);
const folder = BackupFolder(
  id: '/home/me/Proton Drive/Worthly',
  name: 'Worthly',
);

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
  MemoryBackupFolders? folders,
  FakeDevice? device,
  bool withBackups = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = AppState(
    storage: MemoryStorage(data ?? _data()),
    rates: RateSource(client: fakeRates()),
    device: device ?? FakeDevice(),
    backups: withBackups
        ? AutoBackups(
            folders: folders ?? MemoryBackupFolders(),
            keys: MemoryBackupKeyStore(),
          )
        : null,
    autoBackupDelay: Duration.zero,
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
  test('the summary says how backups stand', () {
    final state = makeState(data: _data());
    expect(autoBackupSummary(state), contains('folder you pick'));
    expect(formatWhen(DateTime(2026, 12, 4, 9, 7)), '4 Dec 2026 at 09:07');
    expect(folderNote(TargetPlatform.android), contains("can't be picked"));
    expect(folderNote(TargetPlatform.linux), contains('rclone'));
    expect(folderNote(TargetPlatform.windows), isNull);
  });

  for (final size in [phone, computer]) {
    testWidgets('turn on, then a change backs up again (${size.width})', (
      tester,
    ) async {
      final folders = MemoryBackupFolders()..nextPick = folder;
      final state = await _pump(
        tester,
        size: size,
        folders: folders,
        data: _data(
          settings: const Settings(homeCurrency: 'USD', passwordBackups: false),
        ),
      );
      await _openSettings(tester);
      await _scrollTo(tester, find.text('Back up automatically'));
      await tester.tap(find.text('Back up automatically'));
      await tester.pumpAndSettle();
      expect(find.text('Backed up to Worthly and checked.'), findsOneWidget);
      expect(
        find.textContaining('Last backup 14 Dec 2026 at 10:05 in Worthly'),
        findsOneWidget,
      );
      expect(find.text('Folder: Worthly'), findsOneWidget);
      expect(state.autoBackupOn, isTrue);
      expect(folders.files[folder.id]!.keys, ['worthly-auto-2026-12-14.json']);

      // Off keeps the folder.
      ScaffoldMessenger.of(tester.element(find.text('Folder: Worthly')))
          .removeCurrentSnackBar();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back up automatically'));
      await tester.pumpAndSettle();
      expect(state.autoBackupOn, isFalse);
      expect(find.text('Folder: Worthly'), findsNothing);
    });
  }

  testWidgets('with password protection, asks for the password first', (
    tester,
  ) async {
    final folders = MemoryBackupFolders()..nextPick = folder;
    final state = await _pump(tester, folders: folders);
    await _openSettings(tester);
    await _scrollTo(tester, find.text('Back up automatically'));
    await tester.tap(find.text('Back up automatically'));
    await tester.pumpAndSettle();
    expect(find.text('Lock automatic backups'), findsOneWidget);
    expect(find.textContaining('takes the password'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(state.autoBackupOn, isFalse);
    expect(folders.files, isEmpty);
  });

  testWidgets('cancelling the folder picker leaves it off', (tester) async {
    final state = await _pump(tester);
    await _openSettings(tester);
    await _scrollTo(tester, find.text('Back up automatically'));
    await tester.tap(find.text('Back up automatically'));
    await tester.pumpAndSettle();
    expect(state.autoBackupOn, isFalse);
  });

  testWidgets('no automatic backups where no folder can be picked', (
    tester,
  ) async {
    await _pump(tester, withBackups: false);
    await _openSettings(tester);
    await _scrollTo(tester, find.text('Check a backup file'));
    expect(find.text('Back up automatically'), findsNothing);
  });

  testWidgets('a failed backup shows on the Log and in Settings', (
    tester,
  ) async {
    final folders = MemoryBackupFolders()
      ..writeError = const BackupFolderException(
        "Worthly can't open Worthly any more. Pick the folder again.",
        gone: true,
      );
    final state = await _pump(
      tester,
      folders: folders,
      data: _data(
        settings: const Settings(
          homeCurrency: 'USD',
          autoBackup: true,
          backupFolder: folder,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(state.autoBackupProblem, isNotNull);
    expect(find.text("The automatic backup didn't work"), findsOneWidget);
    expect(find.textContaining('Pick the folder again'), findsOneWidget);

    folders.writeError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Backed up and checked.'), findsOneWidget);
    expect(find.text("The automatic backup didn't work"), findsNothing);
  });
}
