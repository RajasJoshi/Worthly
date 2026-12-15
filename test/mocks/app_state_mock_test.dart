// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/device.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';

import '../helpers.dart';
import 'mocks.dart';

void main() {
  setUpAll(registerFallbacks);

  late MockStorage storage;
  late MockRateSource rates;
  late MockDevice device;
  final now = DateTime(2026, 12, 14, 10);

  AppState make() => AppState(
    storage: storage,
    rates: rates,
    device: device,
    clock: () => now,
  );

  final cash = entry(DateTime(2026, 11, 1), const [
    Item(name: 'Cash', currency: 'USD', value: 100),
  ]);

  setUp(() {
    storage = MockStorage();
    rates = MockRateSource();
    device = MockDevice();
    when(() => device.canLock).thenReturn(true);
    when(() => storage.load()).thenAnswer((_) async => AppData());
    when(() => storage.save(any())).thenAnswer((_) async {});
  });

  group('storage', () {
    test('a file that cannot be read is never saved over', () async {
      when(
        () => storage.load(),
      ).thenThrow(const StorageException('Your saved data could not be read.'));
      final s = make();
      await s.init();
      expect(s.loadError, isNotNull);

      await s.finishWelcome('EUR');
      await s.saveEntry(cash);
      verifyNever(() => storage.save(any()));
      // The change still shows, so the user sees what they did.
      expect(s.entries, hasLength(1));
    });

    test(
      'a failed save reaches the caller and keeps the change in memory',
      () async {
        final s = make();
        await s.init();
        when(() => storage.save(any()))
            .thenThrow(const FileSystemException('No space left on device'));

        await expectLater(
          s.saveEntry(cash),
          throwsA(isA<FileSystemException>()),
        );
        expect(s.entries.single.id, cash.id);
      },
    );

    test('each change saves once, with the time it changed', () async {
      final s = make();
      await s.init();
      await s.saveEntry(cash);

      final saved =
          verify(() => storage.save(captureAny())).captured.single as AppData;
      expect(saved.entries.single.id, cash.id);
      expect(saved.changedAt, now);
    });

    test('noting a backup does not count as a change', () async {
      final s = make();
      await s.init();
      await s.markBackedUp();

      final saved =
          verify(() => storage.save(captureAny())).captured.single as AppData;
      expect(saved.changedAt, isNull);
      expect(saved.settings.lastBackupAt, now);
      expect(saved.needsBackup, isFalse);
    });

    test('restore keeps a copy before it saves over the data', () async {
      when(() => storage.load())
          .thenAnswer((_) async => AppData(entries: [cash]));
      when(() => storage.saveCopy(any(), any()))
          .thenAnswer((_) async => 'before-restore-copy.json');
      final s = make();
      await s.init();

      final backup = AppData(
        entries: [
          entry(DateTime(2026, 10, 1), const [
            Item(name: 'Savings', currency: 'EUR', value: 250),
          ]),
        ],
      );
      final copy = await s.restore(backup);
      expect(copy, 'before-restore-copy.json');
      final calls = verifyInOrder([
        () => storage.saveCopy(captureAny(), 'before-restore'),
        () => storage.save(captureAny()),
      ]);
      // The copy holds the old data, and the backup is what gets saved.
      final kept = calls[0].captured.single as AppData;
      final saved = calls[1].captured.single as AppData;
      expect(kept.entries.single.items.single.name, 'Cash');
      expect(saved.entries.single.items.single.name, 'Savings');
      expect(s.entries.single.items.single.name, 'Savings');
    });

    test('if the copy fails, the data is not replaced', () async {
      when(() => storage.load())
          .thenAnswer((_) async => AppData(entries: [cash]));
      when(() => storage.saveCopy(any(), any()))
          .thenThrow(const FileSystemException('Read-only file system'));
      final s = make();
      await s.init();

      await expectLater(
        s.restore(AppData()),
        throwsA(isA<FileSystemException>()),
      );
      verifyNever(() => storage.save(any()));
      expect(s.entries.single.id, cash.id);
    });
  });

  group('rates', () {
    test(
      'filling missing rates stops at the first failure and saves once',
      () async {
        final noRates = [
          for (final d in [1, 2, 3])
            Entry(
              id: 'e$d',
              date: DateTime(2026, d, 1),
              rates: const Rates(base: 'USD'),
              items: const [Item(name: 'Flat', currency: 'EUR', value: 1)],
            ),
        ];
        when(() => storage.load())
            .thenAnswer((_) async => AppData(entries: noRates));
        var calls = 0;
        when(
          () => rates.fetch(any(), any(), today: any(named: 'today')),
        ).thenAnswer((inv) async {
          if (++calls == 2) throw const RateException('Could not fetch rates.');
          return Rates(base: 'USD', values: const {'EUR': 1.08});
        });
        final s = make();
        await s.init();

        expect(await s.fillMissingRates(), 1);
        // The third date is not tried after the second one fails.
        verify(() => rates.fetch(any(), 'USD', today: DateTime(2026, 12, 14)))
            .called(2);
        verify(() => storage.save(any())).called(1);
        expect(s.entriesMissingRates, hasLength(2));
      },
    );

    test('nothing is saved when no rate could be filled', () async {
      when(() => storage.load()).thenAnswer(
        (_) async => AppData(
          entries: [
            Entry(
              id: 'e1',
              date: DateTime(2026, 1, 1),
              rates: const Rates(base: 'USD'),
              items: const [Item(name: 'Flat', currency: 'EUR', value: 1)],
            ),
          ],
        ),
      );
      when(() => rates.fetch(any(), any(), today: any(named: 'today')))
          .thenThrow(const RateException('Could not fetch rates.'));
      final s = make();
      await s.init();

      expect(await s.fillMissingRates(), 0);
      verifyNever(() => storage.save(any()));
    });
  });

  group('lock', () {
    test('the lock is not turned on if the device password fails', () async {
      when(() => device.unlock(any()))
          .thenAnswer((_) async => UnlockResult.failed);
      final s = make();
      await s.init();

      expect(await s.setLock(true), UnlockResult.failed);
      verifyNever(() => storage.save(any()));
      expect(s.settings.lockApp, isFalse);
    });

    test('the lock is refused when the device has no screen lock', () async {
      when(() => device.unlock(any()))
          .thenAnswer((_) async => UnlockResult.noScreenLock);
      final s = make();
      await s.init();

      expect(await s.setLock(true), UnlockResult.noScreenLock);
      verify(() => device.unlock('Confirm it is you')).called(1);
      verifyNever(() => storage.save(any()));
      expect(s.settings.lockApp, isFalse);
    });

    test('turning the lock off does not ask for the password', () async {
      when(() => storage.load()).thenAnswer(
        (_) async => AppData(settings: const Settings(lockApp: true)),
      );
      when(() => device.unlock(any()))
          .thenAnswer((_) async => UnlockResult.unlocked);
      final s = make();
      await s.init();
      expect(s.locked, isTrue);

      expect(await s.setLock(false), UnlockResult.unlocked);
      verifyNever(() => device.unlock(any()));
      final saved =
          verify(() => storage.save(captureAny())).captured.single as AppData;
      expect(saved.settings.lockApp, isFalse);
    });

    test('a failed unlock keeps the app locked', () async {
      when(() => storage.load()).thenAnswer(
        (_) async => AppData(settings: const Settings(lockApp: true)),
      );
      when(() => device.unlock(any()))
          .thenAnswer((_) async => UnlockResult.failed);
      final s = make();
      await s.init();

      expect(await s.unlock(), UnlockResult.failed);
      expect(s.locked, isTrue);
      expect(s.needsScreenLock, isFalse);
    });

    test('a device without a screen lock keeps the app locked', () async {
      when(() => storage.load()).thenAnswer(
        (_) async => AppData(settings: const Settings(lockApp: true)),
      );
      when(() => device.unlock(any()))
          .thenAnswer((_) async => UnlockResult.noScreenLock);
      final s = make();
      await s.init();

      expect(await s.unlock(), UnlockResult.noScreenLock);
      expect(s.locked, isTrue);
      expect(s.needsScreenLock, isTrue);
      verifyNever(() => storage.save(any()));
    });

    test('on a device that cannot lock, the lock setting is ignored', () async {
      when(() => device.canLock).thenReturn(false);
      when(() => storage.load()).thenAnswer(
        (_) async => AppData(settings: const Settings(lockApp: true)),
      );
      final s = make();
      await s.init();

      expect(s.locked, isFalse);
      s.resumed();
      expect(s.locked, isFalse);
      verifyNever(() => device.unlock(any()));
    });
  });
}
