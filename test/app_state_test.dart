// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/device.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('welcome sets the home currency and saves', () async {
    final s = makeState();
    await s.init();
    expect(s.settings.homeCurrency, isNull);
    await s.finishWelcome('INR');
    expect((s.storage as MemoryStorage).data!.settings.homeCurrency, 'INR');
    expect(s.data.needsBackup, isTrue);
  });

  test('one entry per date', () async {
    final s = makeState(
      data: AppData(settings: const Settings(homeCurrency: 'USD')),
    );
    await s.init();
    final item = const Item(name: 'Cash', currency: 'USD', value: 1);
    expect(
      await s.saveEntry(entry(DateTime(2026, 1, 1), [item], id: 'a')),
      isNull,
    );
    expect(
      await s.saveEntry(entry(DateTime(2026, 1, 1), [item], id: 'b')),
      contains('already an entry'),
    );
    expect(
      await s.saveEntry(entry(DateTime(2026, 1, 2), const [], id: 'c')),
      'Add at least one item.',
    );
    // Editing the same entry keeps its date.
    expect(
      await s.saveEntry(
        entry(DateTime(2026, 1, 1), [item.copyWith(value: 2)], id: 'a'),
      ),
      isNull,
    );
    expect(s.entries.single.items.single.value, 2);
    await s.deleteEntry('a');
    expect(s.entries, isEmpty);
  });

  test('missing rates can be fetched later; typed rates are kept', () async {
    final s = makeState(
      data: AppData(
        settings: const Settings(homeCurrency: 'USD'),
        entries: [
          entry(DateTime(2026, 1, 5), const [
            Item(name: 'Savings', currency: 'EUR', value: 100),
          ], rates: const Rates(base: 'USD')),
          entry(
            DateTime(2026, 2, 5),
            const [
              Item(name: 'Flat', currency: 'JPY', value: 100),
              Item(name: 'Euros', currency: 'EUR', value: 5),
            ],
            rates: const Rates(
              base: 'USD',
              values: {'JPY': 0.01},
              manual: true,
            ),
          ),
        ],
      ),
    );
    await s.init();
    expect(s.entriesMissingRates.length, 2);
    expect(await s.fillMissingRates(), 2);
    expect(s.entriesMissingRates, isEmpty);
    expect(s.entries.first.rates.unit('EUR'), closeTo(1.08, 1e-5));
    expect(s.entries.last.rates.unit('JPY'), 0.01);
  });

  test('restore keeps a copy and this device\'s lock setting', () async {
    final s = makeState(
      data: AppData(
        settings: const Settings(homeCurrency: 'USD', lockApp: true),
        entries: [entry(DateTime(2026, 1, 1), const [])],
      ),
    );
    await s.init();
    await s.unlock();
    final backup = AppData(settings: const Settings(homeCurrency: 'EUR'));
    await s.restore(backup);
    expect(s.home, 'EUR');
    expect(s.settings.lockApp, isTrue);
    expect((s.storage as MemoryStorage).copies.keys, ['before-restore']);
  });

  test('locks on start and on return when the lock is on', () async {
    final device = FakeDevice();
    final s = makeState(
      device: device,
      data: AppData(
        settings: const Settings(
          homeCurrency: 'USD',
          lockApp: true,
          hideOnOpen: true,
        ),
      ),
    );
    await s.init();
    expect(s.locked, isTrue);
    expect(s.hidden, isTrue);
    expect(await s.unlock(), UnlockResult.unlocked);
    s.toggleHidden();
    s.resumed();
    expect(s.locked, isTrue);
    expect(s.hidden, isTrue);
    device.unlockResult = UnlockResult.failed;
    expect(await s.unlock(), UnlockResult.failed);
    expect(s.locked, isTrue);
  });

  test('a device that lost its screen lock stays locked', () async {
    final device = FakeDevice(unlockResult: UnlockResult.noScreenLock);
    final data = AppData(
      settings: const Settings(homeCurrency: 'USD', lockApp: true),
      entries: [entry(DateTime(2026, 1, 1), const [])],
    );
    final s = makeState(device: device, data: data);
    await s.init();
    expect(await s.unlock(), UnlockResult.noScreenLock);
    expect(s.locked, isTrue);
    expect(s.needsScreenLock, isTrue);
    // Nothing is deleted or turned off while it waits.
    expect(s.settings.lockApp, isTrue);
    expect(s.entries, hasLength(1));

    // Once a screen lock is set up again, unlocking works as usual.
    device.unlockResult = UnlockResult.unlocked;
    expect(await s.unlock(), UnlockResult.unlocked);
    expect(s.locked, isFalse);
    expect(s.needsScreenLock, isFalse);
  });

  test('turning the lock on needs the device password first', () async {
    final device = FakeDevice(unlockResult: UnlockResult.failed);
    final s = makeState(
      device: device,
      data: AppData(settings: const Settings(homeCurrency: 'USD')),
    );
    await s.init();
    expect(await s.setLock(true), UnlockResult.failed);
    expect(s.settings.lockApp, isFalse);
  });

  test('the lock is refused on a device with no screen lock', () async {
    final device = FakeDevice(unlockResult: UnlockResult.noScreenLock);
    final s = makeState(
      device: device,
      data: AppData(settings: const Settings(homeCurrency: 'USD')),
    );
    await s.init();
    expect(await s.setLock(true), UnlockResult.noScreenLock);
    expect(s.settings.lockApp, isFalse);
    expect((s.storage as MemoryStorage).saves, 0);
  });

  test(
    'the screen is private while the lock or hidden amounts is on',
    () async {
      final device = FakeDevice();
      final s = makeState(
        device: device,
        data: AppData(settings: const Settings(homeCurrency: 'USD')),
      );
      await s.init();
      expect(device.privateScreen, [false]);

      await s.updateSettings(s.settings.copyWith(hideOnOpen: true));
      expect(s.privateScreen, isTrue);
      expect(await s.setLock(true), UnlockResult.unlocked);
      await s.updateSettings(s.settings.copyWith(hideOnOpen: false));
      expect(s.privateScreen, isTrue);
      expect(await s.setLock(false), UnlockResult.unlocked);
      expect(s.privateScreen, isFalse);
      // Only changes are sent, not every save.
      await s.updateSettings(s.settings.copyWith(reminder: ReminderEvery.off));
      expect(device.privateScreen, [false, true, false]);
    },
  );

  test('the screen is private from the start when the lock is on', () async {
    final device = FakeDevice();
    final s = makeState(
      device: device,
      data: AppData(
        settings: const Settings(homeCurrency: 'USD', lockApp: true),
      ),
    );
    await s.init();
    expect(device.privateScreen, [true]);
  });

  test('a lock setting with no lock on this platform is not private', () async {
    final device = FakeDevice(canLock: false);
    final s = makeState(
      device: device,
      data: AppData(
        settings: const Settings(homeCurrency: 'USD', lockApp: true),
      ),
    );
    await s.init();
    expect(device.privateScreen, [false]);
  });

  test('a damaged data file is never overwritten', () async {
    final broken = _BrokenStorage();
    final st = AppState(
      storage: broken,
      rates: RateSource(client: fakeRates()),
      device: FakeDevice(),
    );
    await st.init();
    expect(st.loadError, isNotNull);
    await st.finishWelcome('USD');
    expect(broken.saves, 0);
  });

  test('monthly reminder after 30 days', () async {
    final s = makeState(
      now: DateTime(2026, 12, 14),
      data: AppData(
        settings: const Settings(homeCurrency: 'USD'),
        entries: [entry(DateTime(2026, 11, 10), const [])],
      ),
    );
    await s.init();
    expect(s.reminderDue, isTrue);
  });
}

class _BrokenStorage extends MemoryStorage {
  @override
  Future<AppData?> load() async => throw const StorageException('Bad file');
}
