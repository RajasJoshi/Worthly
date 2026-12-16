// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'backup.dart';
import 'calc.dart';
import 'device.dart';
import 'model.dart';
import 'rates.dart';
import 'storage.dart';
import 'updates.dart';

/// Everything the screens read and change. Every change is saved at once.
class AppState extends ChangeNotifier {
  AppState({
    required this.storage,
    required this.rates,
    required this.device,
    this.updates,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  final Storage storage;
  final RateSource rates;
  final Device device;

  /// Checks for and installs new releases. Null in builds without the
  /// updater, such as app store builds, and in most tests.
  final Updater? updates;
  final DateTime Function() clock;

  AppData data = AppData();
  bool loaded = false;

  /// Set when saved data exists but could not be read. The app then does
  /// not save, so the file is never overwritten.
  String? loadError;

  bool locked = false;
  bool hidden = false;

  /// True when the last try to unlock found that the device has no screen
  /// lock. The app stays locked; the lock screen says to set one up.
  bool needsScreenLock = false;

  /// "Show in" currency. Changes only the view, never the home currency.
  String? _view;

  Settings get settings => data.settings;
  List<Entry> get entries => data.entries;
  String get home => settings.homeCurrency ?? 'USD';
  String get view => _view ?? home;
  bool get indian => settings.indianGrouping;
  DateTime get today => dateOnly(clock());
  bool get lockAvailable => device.canLock;

  Future<void> init() async {
    try {
      data = await storage.load() ?? AppData();
    } on StorageException catch (e) {
      loadError = e.message;
    }
    hidden = settings.hideOnOpen;
    locked = settings.lockApp && device.canLock;
    _syncPrivateScreen();
    loaded = true;
    notifyListeners();
    final u = updates;
    if (u != null) {
      await u.cleanUp();
      if (settings.checkForUpdates) unawaited(u.check());
    }
  }

  Future<void> _commit(AppData next, {bool changed = true}) async {
    data = changed ? next.copyWith(changedAt: clock()) : next;
    _syncPrivateScreen();
    notifyListeners();
    if (loadError == null) await storage.save(data);
  }

  /// Whether the screen is kept out of the recent apps on Android 12 and
  /// earlier, where doing so also blocks screenshots: only while the app
  /// lock or hiding amounts on opening is on. Android 13 and later always
  /// keep it out, with screenshots still allowed.
  bool get privateScreen =>
      (settings.lockApp && device.canLock) || settings.hideOnOpen;

  bool? _privateScreenSent;

  void _syncPrivateScreen() {
    final on = privateScreen;
    if (on == _privateScreenSent) return;
    _privateScreenSent = on;
    device.setPrivateScreen(on);
  }

  // View

  void setView(String? code) {
    _view = code == home ? null : code;
    notifyListeners();
  }

  void toggleHidden() {
    hidden = !hidden;
    notifyListeners();
  }

  /// Called when the app comes back to the front.
  void resumed() {
    var changed = false;
    if (settings.lockApp && device.canLock && !locked) {
      locked = true;
      changed = true;
    }
    if (settings.hideOnOpen && !hidden) {
      hidden = true;
      changed = true;
    }
    if (changed) notifyListeners();
    unawaited(updates?.resumed(automatic: settings.checkForUpdates));
  }

  /// Stays locked unless the device confirms it's the owner. A device
  /// that lost its screen lock keeps the app locked, with nothing deleted,
  /// until a screen lock is set up again.
  Future<UnlockResult> unlock() async {
    final result = await device.unlock('Unlock Worthly');
    if (result == UnlockResult.unlocked) locked = false;
    needsScreenLock = result == UnlockResult.noScreenLock;
    notifyListeners();
    return result;
  }

  // Settings

  Future<void> finishWelcome(String homeCurrency) => _commit(
    data.copyWith(settings: settings.copyWith(homeCurrency: homeCurrency)),
  );

  Future<void> updateSettings(Settings next) async {
    if (next.homeCurrency != settings.homeCurrency) _view = null;
    final checks = next.checkForUpdates;
    final checkedBefore = settings.checkForUpdates;
    await _commit(data.copyWith(settings: next));
    if (checks && !checkedBefore) {
      unawaited(updates?.check());
    } else if (!checks && checkedBefore) {
      updates?.clear();
    }
  }

  /// Turning the lock on asks for the device password first, so nobody
  /// locks themselves out. It is refused, with
  /// [UnlockResult.noScreenLock], on a device with no screen lock, where
  /// the lock could only open without asking. Turning it off never asks.
  Future<UnlockResult> setLock(bool on) async {
    if (on) {
      final result = await device.unlock('Confirm it is you');
      if (result != UnlockResult.unlocked) return result;
    }
    await updateSettings(settings.copyWith(lockApp: on));
    return UnlockResult.unlocked;
  }

  // Entries

  Entry? get latest => entries.isEmpty ? null : entries.last;

  bool dateTaken(DateTime date, {String? exceptId}) =>
      entries.any((e) => e.date == dateOnly(date) && e.id != exceptId);

  /// The entry to start a new one from: the latest one before [date].
  Entry? entryBefore(DateTime date) {
    Entry? best;
    for (final e in entries) {
      if (e.date.isBefore(dateOnly(date))) best = e;
    }
    return best;
  }

  /// Returns an error to show, or null when saved.
  Future<String?> saveEntry(Entry entry) async {
    if (entry.items.isEmpty) return 'Add at least one item.';
    if (dateTaken(entry.date, exceptId: entry.id)) {
      return 'There is already an entry for this date. Edit that one instead.';
    }
    final list = [
      for (final e in entries)
        if (e.id != entry.id) e,
      entry,
    ];
    await _commit(data.copyWith(entries: list));
    return null;
  }

  Future<void> deleteEntry(String id) => _commit(
    data.copyWith(
      entries: [
        for (final e in entries)
          if (e.id != id) e,
      ],
    ),
  );

  Future<Rates> fetchRates(DateTime date) =>
      rates.fetch(date, home, today: today);

  /// Entries left off the chart because a rate is missing.
  List<Entry> get entriesMissingRates => [
    for (final e in entries)
      if (entryNet(e, home) == null) e,
  ];

  /// Tries to fetch rates for entries that lack them. Returns how many
  /// were filled.
  Future<int> fillMissingRates() async {
    var filled = 0;
    final updated = <String, Entry>{};
    for (final e in entriesMissingRates) {
      try {
        final r = await fetchRates(e.date);
        final merged = Rates(
          base: r.base,
          values: {...r.values},
          publishedOn: r.publishedOn,
        );
        updated[e.id] = e.copyWith(rates: _keepTyped(e.rates, merged));
        filled++;
      } on RateException {
        break;
      }
    }
    if (updated.isNotEmpty) {
      await _commit(
        data.copyWith(entries: [for (final e in entries) updated[e.id] ?? e]),
      );
    }
    return filled;
  }

  /// Keeps rates the user typed, in the base of the fetched rates.
  Rates _keepTyped(Rates old, Rates fetched) {
    if (!old.manual) return fetched;
    var out = fetched;
    for (final code in old.values.keys) {
      final v = old.convert(1, code, fetched.base);
      if (v != null) out = out.withValue(code, v);
    }
    return out;
  }

  // Import, backup and restore

  /// Adds imported entries. Dates that already exist were left out when
  /// the file was checked.
  Future<void> importEntries(List<Entry> imported) async {
    await _commit(
      data.copyWith(
        entries: [
          ...entries,
          for (final e in imported)
            if (!dateTaken(e.date)) e,
        ],
      ),
    );
  }

  Future<void> markBackedUp() => _commit(
    data.copyWith(settings: settings.copyWith(lastBackupAt: clock())),
    changed: false,
  );

  /// Replaces all data with [backup]. A copy of the current data is saved
  /// first. The lock and update check settings belong to this device and
  /// are kept.
  Future<String?> restore(AppData backup) async {
    String? copy;
    if (entries.isNotEmpty || settings.homeCurrency != null) {
      copy = await storage.saveCopy(data, 'before-restore');
    }
    _view = null;
    await _commit(
      backup.copyWith(
        settings: backup.settings.copyWith(
          lockApp: settings.lockApp,
          checkForUpdates: settings.checkForUpdates,
        ),
      ),
      changed: false,
    );
    return copy;
  }

  /// A reminder is due a month after the latest entry.
  bool get reminderDue {
    final last = latest;
    if (!settings.monthlyReminder || last == null) return false;
    return today.difference(last.date).inDays >= 30;
  }

  RestorePreview previewRestore(AppData backup) => RestorePreview(backup, data);
}
