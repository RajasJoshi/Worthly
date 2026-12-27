// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'auto_backup.dart';
import 'backup.dart';
import 'calc.dart';
import 'device.dart';
import 'goal.dart';
import 'live_prices.dart';
import 'model.dart';
import 'rates.dart';
import 'reminders.dart';
import 'storage.dart';
import 'updates.dart';
import 'wallpaper_colours.dart';

/// Everything the screens read and change. Every change is saved at once.
class AppState extends ChangeNotifier {
  AppState({
    required this.storage,
    required this.rates,
    required this.device,
    this.updates,
    this.reminders,
    this.wallpaper,
    this.backups,
    this.prices,
    this.priceKeys,
    this.autoBackupDelay = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  final Storage storage;
  final RateSource rates;
  final Device device;

  /// Checks for and installs new releases. Null in builds without the
  /// updater, such as app store builds, and in most tests.
  final Updater? updates;

  /// Sends the reminder as a system notification. Null where the app
  /// builds without it, and in most tests; the reminder then only shows
  /// in the app.
  final ReminderScheduler? reminders;

  /// Reads the wallpaper's colour on Android 12 and later. Null in most
  /// tests.
  final WallpaperColours? wallpaper;

  /// Writes automatic backups. Null where no folder can be picked, and in
  /// most tests.
  final AutoBackups? backups;

  /// Fetches live prices for linked items. Null in most tests, and then
  /// prices are only typed.
  final PriceSource? prices;

  /// Keeps the Alpha Vantage key outside the data file.
  final PriceKeyStore? priceKeys;

  /// The user's Alpha Vantage key, for share prices. Null until they add
  /// one.
  String? alphaVantageKey;

  /// How long after a change the automatic backup waits, so a burst of
  /// changes makes one backup.
  final Duration autoBackupDelay;
  final DateTime Function() clock;

  /// The wallpaper's colour as 0xAARRGGBB, for [Accent.wallpaper]. Null
  /// where the system gives none, and until it has been read.
  int? wallpaperSeed;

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
    wallpaperSeed = await wallpaper?.seed();
    alphaVantageKey = await priceKeys?.load();
    loaded = true;
    notifyListeners();
    await _syncReminder();
    if (autoBackupOn) unawaited(_startupBackup());
    final u = updates;
    if (u != null) {
      await u.cleanUp();
      await u.setDownloadAhead(
        settings.checkForUpdates && settings.downloadUpdates,
      );
      if (settings.checkForUpdates) unawaited(u.check());
    }
  }

  Future<void> _commit(AppData next, {bool changed = true}) async {
    data = changed ? next.copyWith(changedAt: clock()) : next;
    _syncPrivateScreen();
    notifyListeners();
    if (loadError == null) await storage.save(data);
    await _syncReminder();
    if (changed && autoBackupOn) _scheduleBackup();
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
    unawaited(_syncReminder(force: true));
    unawaited(_readWallpaper());
  }

  /// The wallpaper may have changed while the app was away.
  Future<void> _readWallpaper() async {
    final w = wallpaper;
    if (w == null) return;
    final seed = await w.seed();
    if (seed == wallpaperSeed) return;
    wallpaperSeed = seed;
    notifyListeners();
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
    final u = updates;
    final ahead = checks && next.downloadUpdates;
    if (u != null && ahead != u.downloadAhead) {
      unawaited(u.setDownloadAhead(ahead));
    }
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

  bool get livePricesAvailable => prices != null;

  /// Live prices for [requests], for an entry dated [date]. Each result
  /// says the price or why there is none.
  Future<List<PriceResult>> fetchPrices(
    DateTime date,
    List<PriceRequest> requests,
  ) async {
    final p = prices;
    if (p == null || requests.isEmpty) {
      return [
        for (final _ in requests)
          const PriceResult.failed('Live prices aren’t in this build.'),
      ];
    }
    return priceAll(
      p,
      requests,
      date: date,
      today: today,
      premiums: settings.metalPremiums,
      alphaVantageKey: alphaVantageKey,
    );
  }

  /// Saves the Alpha Vantage key, or removes it when empty.
  Future<void> setAlphaVantageKey(String? key) async {
    final k = key?.trim() ?? '';
    await priceKeys?.save(k.isEmpty ? null : k);
    alphaVantageKey = k.isEmpty ? null : k;
    notifyListeners();
  }

  /// Sets the percentage added to the world price of [metal] in
  /// [currency], or goes back to the usual one when null.
  Future<void> setMetalPremium(
    String currency,
    String metal,
    double? percent,
  ) => updateSettings(
    settings.copyWith(
      metalPremiums: settings.metalPremiums.withValue(currency, metal, percent),
    ),
  );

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
  /// first. The lock and update settings belong to this device and
  /// are kept.
  Future<String?> restore(AppData backup) async {
    String? copy;
    if (entries.isNotEmpty || settings.homeCurrency != null) {
      copy = await storage.saveCopy(data, 'before-restore');
    }
    _view = null;
    await _commit(
      backup.copyWith(
        settings: Settings.fromJson({
          ...backup.settings.toJson(),
          // This device's own settings.
          'lockApp': settings.lockApp,
          'checkForUpdates': settings.checkForUpdates,
          'downloadUpdates': settings.downloadUpdates,
          'autoBackup': settings.autoBackup,
          'backupFolder': settings.backupFolder?.toJson(),
          'backupStatus': settings.backupStatus?.toJson(),
          'livePrices': settings.livePrices,
        }),
      ),
      changed: false,
    );
    // The folder should hold what is here now.
    if (autoBackupOn) _scheduleBackup();
    return copy;
  }

  // Automatic backups

  bool get autoBackupOn =>
      backups != null &&
      settings.autoBackup &&
      settings.backupFolder != null &&
      loadError == null;

  /// True when something changed after the last automatic backup that
  /// passed its check.
  bool get autoBackupBehind {
    final s = settings.backupStatus;
    final changed = data.changedAt;
    if (s == null || !s.ok) return true;
    return changed != null && changed.isAfter(s.at);
  }

  /// The automatic backup failed, or its check did. Shown on the Log.
  String? get autoBackupProblem {
    if (!autoBackupOn) return null;
    return settings.backupStatus?.problem;
  }

  Timer? _backupTimer;
  Future<BackupStatus?>? _backingUp;

  void _scheduleBackup() {
    _backupTimer?.cancel();
    _backupTimer = Timer(autoBackupDelay, () => unawaited(backUpNow()));
  }

  /// Done when no automatic backup is waiting or running. For tests.
  Future<void> get backupsIdle async {
    while (_backupTimer?.isActive == true || _backingUp != null) {
      await (_backingUp ?? Future<void>.delayed(autoBackupDelay));
    }
  }

  /// On opening: back up what changed since the last backup, or else read
  /// the newest backup back to check it can still be restored.
  Future<void> _startupBackup() async {
    if (autoBackupBehind) {
      await backUpNow();
      return;
    }
    final b = backups!;
    final status = await _run(
      () => b.checkLatest(data, settings.backupFolder!, clock()),
    );
    if (status != null && !status.ok) await backUpNow();
  }

  /// Writes and checks an automatic backup now. Null when automatic
  /// backups are off.
  Future<BackupStatus?> backUpNow() {
    _backupTimer?.cancel();
    final b = backups;
    if (!autoBackupOn || b == null) return Future.value();
    return _run(() => b.run(data, settings.backupFolder!, clock()));
  }

  Future<BackupStatus?> _run(Future<BackupStatus> Function() work) async {
    // One at a time; a change during a backup makes another after it.
    while (_backingUp != null) {
      await _backingUp;
    }
    final folder = settings.backupFolder;
    final job = work();
    _backingUp = job;
    try {
      final status = await job;
      // The folder may have been changed or turned off meanwhile.
      if (!autoBackupOn || settings.backupFolder != folder) return status;
      await _commit(
        data.copyWith(
          settings: settings.copyWith(
            backupStatus: status,
            lastBackupAt: status.ok && status.file != null ? status.at : null,
          ),
        ),
        changed: false,
      );
      return status;
    } finally {
      _backingUp = null;
    }
  }

  /// Turns automatic backups on or off, and makes the first backup when
  /// on. A new [folder] replaces the old one. Turning them off keeps the
  /// folder, so turning them on again needs no new pick.
  Future<BackupStatus?> setAutoBackup(bool on, {BackupFolder? folder}) async {
    final b = backups;
    if (b == null) return null;
    final old = settings.backupFolder;
    final next = folder ?? old;
    if (old != null && next != old) await b.folders.release(old);
    await _commit(
      data.copyWith(
        settings: Settings.fromJson({
          ...settings.toJson(),
          'autoBackup': on && next != null,
          'backupFolder': next?.toJson(),
          // A new folder starts with no backup in it.
          if (next != old) 'backupStatus': null,
        }),
      ),
      changed: false,
    );
    return on ? backUpNow() : null;
  }

  /// Locks automatic backups from now on with [password], or leaves them
  /// unlocked when null. Only a key made from it is kept.
  Future<void> setBackupPassword(String? password) async {
    final b = backups;
    if (b == null) return;
    await b.keys.save(
      password == null ? null : await BackupKey.derive(password),
    );
  }

  @override
  void dispose() {
    _backupTimer?.cancel();
    super.dispose();
  }

  /// Whether automatic backups are locked with a password.
  Future<bool> autoBackupLocked() async => await backups?.keys.load() != null;

  // Goal

  Future<void> setGoal(Goal? goal) => _commit(data.withGoal(goal));

  /// Progress towards the goal, or null with no goal or no entry that has
  /// a total in the goal's currency.
  GoalProgress? get goalProgressNow {
    final g = data.goal;
    return g == null ? null : goalProgress(g, entries, today);
  }

  // Reminders

  /// A reminder is due once the time picked in Settings has passed since
  /// the latest entry.
  bool get reminderDue {
    final last = latest;
    if (last == null) return false;
    final due = settings.reminder.dueAfter(last.date);
    return due != null && !today.isBefore(due);
  }

  /// When the reminder notification is set to arrive, as last sent to the
  /// system. Null for none.
  DateTime? get reminderAt => _reminderSent;
  DateTime? _reminderSent;
  bool _reminderSynced = false;

  /// Whether notifications are allowed, as last asked. Null until asked.
  NotificationAccess? notificationAccess;

  /// Sets the notification for the next reminder, or cancels it. Only a
  /// change is sent, unless [force] is set, as when the app comes back to
  /// the front: then an overdue reminder moves to a week from today.
  Future<void> _syncReminder({bool force = false}) async {
    final r = reminders;
    if (r == null || !r.supported || loadError != null) return;
    final at = nextReminderAt(
      every: settings.reminder,
      lastEntry: latest?.date,
      now: clock(),
    );
    if (_reminderSynced && at == _reminderSent && !force) return;
    _reminderSynced = true;
    _reminderSent = at;
    final text = reminderText(settings.reminder);
    await r.schedule(at, title: text.title, body: text.body);
    final access = await r.access();
    if (access != notificationAccess) {
      notificationAccess = access;
      notifyListeners();
    }
  }

  /// Asks the system to allow notifications. Returns the answer.
  Future<NotificationAccess> allowNotifications() async {
    final r = reminders;
    if (r == null || !r.supported) return NotificationAccess.unsupported;
    final access = await r.requestAccess();
    notificationAccess = access;
    notifyListeners();
    return access;
  }

  /// Changes how often to be reminded. Turning reminders on asks for
  /// notifications where they aren't allowed yet.
  Future<void> setReminder(ReminderEvery every) async {
    await updateSettings(settings.copyWith(reminder: every));
    if (every != ReminderEvery.off &&
        notificationAccess == NotificationAccess.off) {
      await allowNotifications();
    }
  }

  RestorePreview previewRestore(AppData backup) => RestorePreview(backup, data);
}
