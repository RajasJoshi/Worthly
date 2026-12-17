// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/backup.dart';
import 'package:worthly/src/goal.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/reminders.dart';

import 'helpers.dart';
import 'reminder_fakes.dart';

AppData _read(Map<String, dynamic> json) =>
    AppData.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);

Entry _usd(DateTime d, double value, {String? id}) =>
    entry(d, [Item(name: 'Cash', currency: 'USD', value: value)], id: id);

void main() {
  group('goal in the data file', () {
    test('reads back as it was saved', () {
      final data = AppData(
        goal: Goal(
          amount: 2500000,
          currency: 'INR',
          by: DateTime(2030, 12, 31),
        ),
      );
      final back = _read(data.toJson());
      expect(back.goal, data.goal);
      expect(data.toJson()['goal'], {
        'amount': 2500000.0,
        'currency': 'INR',
        'by': '2030-12-31',
      });
    });

    test('a goal without a date', () {
      final back = _read(
        AppData(goal: Goal(amount: 1000, currency: 'USD')).toJson(),
      );
      expect(back.goal, Goal(amount: 1000, currency: 'USD'));
      expect(back.goal!.by, isNull);
    });

    test('files from before 1.3 have no goal and still open', () {
      final back = _read({
        'format': 'worthly',
        'version': 1,
        'settings': {'homeCurrency': 'USD', 'monthlyReminder': true},
        'entries': <Object>[],
      });
      expect(back.goal, isNull);
      expect(back.toJson().containsKey('goal'), isFalse);
    });

    test('a damaged goal is dropped and the rest of the file opens', () {
      for (final bad in <Object?>[
        'lots',
        42,
        <String, Object?>{},
        {'amount': -5, 'currency': 'USD'},
        {'amount': 0, 'currency': 'USD'},
        {'amount': '100', 'currency': 'USD'},
        {'amount': 100, 'currency': 'dollars'},
        {'amount': 100},
      ]) {
        final back = _read({
          'version': 1,
          'goal': bad,
          'entries': [_usd(DateTime(2026, 1, 1), 5).toJson()],
        });
        expect(back.goal, isNull, reason: '$bad');
        expect(back.entries, hasLength(1));
      }
    });

    test('a date that cannot be read is dropped, the goal kept', () {
      final back = _read({
        'version': 1,
        'goal': {'amount': 100, 'currency': 'USD', 'by': 'soon'},
      });
      expect(back.goal, Goal(amount: 100, currency: 'USD'));
    });

    test('copyWith keeps the goal; withGoal sets or clears it', () {
      final data = AppData(goal: Goal(amount: 1, currency: 'USD'));
      expect(data.copyWith(entries: const []).goal, data.goal);
      expect(data.withGoal(null).goal, isNull);
      expect(
        AppData().withGoal(Goal(amount: 2, currency: 'EUR')).goal?.currency,
        'EUR',
      );
    });

    test('backups carry the goal and the reminder', () async {
      final data = AppData(
        settings: const Settings(
          homeCurrency: 'USD',
          reminder: ReminderEvery.week,
        ),
        goal: Goal(amount: 1e6, currency: 'USD', by: DateTime(2031)),
      );
      final plain = await decodeBackup(encodePlain(data));
      expect(plain.goal, data.goal);
      expect(plain.settings.reminder, ReminderEvery.week);
      final locked = await decodeBackup(
        await encodeEncrypted(data, 'correct horse', iterations: 1000),
        password: 'correct horse',
      );
      expect(locked.goal, data.goal);
    });
  });

  group('reminder setting', () {
    Settings read(Map<String, dynamic> j) => Settings.fromJson(j);

    test('defaults to every month', () {
      expect(const Settings().reminder, ReminderEvery.month);
      expect(read({}).reminder, ReminderEvery.month);
    });

    test('files from before 1.3 keep their on or off choice', () {
      expect(read({'monthlyReminder': true}).reminder, ReminderEvery.month);
      expect(read({'monthlyReminder': false}).reminder, ReminderEvery.off);
    });

    test('the new choice wins, and an unknown one falls back', () {
      expect(
        read({'monthlyReminder': true, 'reminder': 'week'}).reminder,
        ReminderEvery.week,
      );
      expect(
        read({'monthlyReminder': false, 'reminder': 'fortnight'}).reminder,
        ReminderEvery.off,
      );
    });

    test('older versions still read on or off', () {
      for (final r in ReminderEvery.values) {
        final j = Settings(reminder: r).toJson();
        expect(j['monthlyReminder'], r != ReminderEvery.off);
        expect(j['reminder'], r.id);
        expect(read(j).reminder, r);
      }
    });
  });

  group('when a reminder is due', () {
    test('a week, a month or 3 months after the last entry', () {
      final last = DateTime(2026, 11, 10);
      expect(ReminderEvery.week.dueAfter(last), DateTime(2026, 11, 17));
      expect(ReminderEvery.month.dueAfter(last), DateTime(2026, 12, 10));
      expect(ReminderEvery.quarter.dueAfter(last), DateTime(2027, 2, 10));
      expect(ReminderEvery.off.dueAfter(last), isNull);
    });

    test('a month after the 31st is the end of a shorter month', () {
      expect(
        ReminderEvery.month.dueAfter(DateTime(2027, 1, 31)),
        DateTime(2027, 2, 28),
      );
      expect(
        ReminderEvery.month.dueAfter(DateTime(2028, 1, 31)),
        DateTime(2028, 2, 29),
      );
      expect(
        ReminderEvery.quarter.dueAfter(DateTime(2026, 11, 30)),
        DateTime(2027, 2, 28),
      );
      expect(
        ReminderEvery.month.dueAfter(DateTime(2026, 12, 15)),
        DateTime(2027, 1, 15),
      );
    });

    test('the notification comes at 10 on the day it is due', () {
      expect(
        nextReminderAt(
          every: ReminderEvery.month,
          lastEntry: DateTime(2026, 12, 1),
          now: DateTime(2026, 12, 14, 18),
        ),
        DateTime(2027, 1, 1, reminderHour),
      );
    });

    test('an overdue reminder nudges again a week later', () {
      expect(
        nextReminderAt(
          every: ReminderEvery.month,
          lastEntry: DateTime(2026, 10, 1),
          now: DateTime(2026, 12, 14, 18),
        ),
        DateTime(2026, 12, 21, reminderHour),
      );
      // Due today, but 10 o'clock has passed.
      expect(
        nextReminderAt(
          every: ReminderEvery.week,
          lastEntry: DateTime(2026, 12, 7),
          now: DateTime(2026, 12, 14, 11),
        ),
        DateTime(2026, 12, 21, reminderHour),
      );
    });

    test('none when off or with no entries', () {
      expect(
        nextReminderAt(
          every: ReminderEvery.off,
          lastEntry: DateTime(2026, 12, 1),
          now: DateTime(2026, 12, 14),
        ),
        isNull,
      );
      expect(
        nextReminderAt(
          every: ReminderEvery.month,
          lastEntry: null,
          now: DateTime(2026, 12, 14),
        ),
        isNull,
      );
    });

    test('the words never hold amounts', () {
      final t = reminderText(ReminderEvery.quarter);
      expect(t.title, 'Time to log your balances');
      expect(t.body, 'It has been 3 months since your last entry in Worthly.');
      expect(t.body, isNot(contains(RegExp(r'\d{2,}'))));
    });
  });

  group('the app and the reminder', () {
    test('in the app: due once the chosen time has passed', () async {
      for (final (every, due) in [
        (ReminderEvery.week, true),
        (ReminderEvery.month, false),
        (ReminderEvery.quarter, false),
        (ReminderEvery.off, false),
      ]) {
        final s = makeState(
          now: DateTime(2026, 12, 14),
          data: AppData(
            settings: Settings(homeCurrency: 'USD', reminder: every),
            entries: [_usd(DateTime(2026, 11, 20), 1)],
          ),
        );
        await s.init();
        expect(s.reminderDue, due, reason: every.id);
      }
    });

    test('schedules on opening, after a new entry and when changed', () async {
      final fake = FakeReminders();
      var now = DateTime(2026, 12, 14, 9);
      final s = makeReminderState(
        reminders: fake,
        clock: () => now,
        data: AppData(
          settings: const Settings(homeCurrency: 'USD'),
          entries: [_usd(DateTime(2026, 12, 1), 1)],
        ),
      );
      await s.init();
      expect(fake.scheduled, [DateTime(2027, 1, 1, 10)]);
      expect(fake.lastTitle, 'Time to log your balances');
      expect(s.reminderAt, DateTime(2027, 1, 1, 10));
      expect(s.notificationAccess, NotificationAccess.allowed);

      await s.saveEntry(_usd(DateTime(2026, 12, 14), 2, id: 'new'));
      expect(fake.scheduled.last, DateTime(2027, 1, 14, 10));

      // A change that doesn't move the reminder sends nothing.
      final sent = fake.scheduled.length;
      await s.updateSettings(s.settings.copyWith(indianGrouping: false));
      expect(fake.scheduled, hasLength(sent));

      await s.setReminder(ReminderEvery.week);
      expect(fake.scheduled.last, DateTime(2026, 12, 21, 10));
      expect(fake.lastBody, contains('a week'));

      await s.setReminder(ReminderEvery.off);
      expect(fake.scheduled.last, isNull);
      expect(s.reminderAt, isNull);
    });

    test('deleting the last entry cancels the notification', () async {
      final fake = FakeReminders();
      final s = makeReminderState(
        reminders: fake,
        data: AppData(
          settings: const Settings(homeCurrency: 'USD'),
          entries: [_usd(DateTime(2026, 12, 1), 1, id: 'only')],
        ),
      );
      await s.init();
      await s.deleteEntry('only');
      expect(fake.scheduled.last, isNull);
    });

    test('coming back to the app moves an overdue reminder on', () async {
      final fake = FakeReminders();
      var now = DateTime(2026, 12, 14, 9);
      final s = makeReminderState(
        reminders: fake,
        clock: () => now,
        data: AppData(
          settings: const Settings(homeCurrency: 'USD'),
          entries: [_usd(DateTime(2026, 10, 1), 1)],
        ),
      );
      await s.init();
      expect(fake.scheduled.last, DateTime(2026, 12, 21, 10));
      now = DateTime(2026, 12, 22, 8);
      s.resumed();
      await pumpEventQueue();
      expect(fake.scheduled.last, DateTime(2026, 12, 29, 10));
    });

    test('platforms without notifications are never asked', () async {
      final fake = FakeReminders(supported: false);
      final s = makeReminderState(
        reminders: fake,
        data: AppData(
          settings: const Settings(homeCurrency: 'USD'),
          entries: [_usd(DateTime(2026, 12, 1), 1)],
        ),
      );
      await s.init();
      await s.setReminder(ReminderEvery.week);
      expect(fake.scheduled, isEmpty);
      expect(fake.requests, 0);
      expect(await s.allowNotifications(), NotificationAccess.unsupported);
    });

    test('turning reminders on asks to allow notifications', () async {
      final fake = FakeReminders(accessNow: NotificationAccess.off);
      final s = makeReminderState(
        reminders: fake,
        data: AppData(
          settings: const Settings(
            homeCurrency: 'USD',
            reminder: ReminderEvery.off,
          ),
          entries: [_usd(DateTime(2026, 12, 1), 1)],
        ),
      );
      await s.init();
      // Off, so nothing to ask for yet.
      expect(fake.requests, 0);
      expect(s.notificationAccess, NotificationAccess.off);
      await s.setReminder(ReminderEvery.month);
      expect(fake.requests, 1);
      expect(s.notificationAccess, NotificationAccess.allowed);
      // Already allowed: no second question.
      await s.setReminder(ReminderEvery.week);
      expect(fake.requests, 1);
    });

    test('a damaged data file schedules nothing', () async {
      final fake = FakeReminders();
      final s = makeReminderState(reminders: fake);
      s.loadError = 'broken';
      await s.finishWelcome('USD');
      expect(fake.scheduled, isEmpty);
    });

    test('restoring a backup brings its goal and reminder', () async {
      final fake = FakeReminders();
      final s = makeReminderState(
        reminders: fake,
        data: AppData(
          settings: const Settings(homeCurrency: 'USD', lockApp: true),
          entries: [_usd(DateTime(2026, 12, 1), 1)],
        ),
      );
      await s.init();
      await s.restore(
        AppData(
          settings: const Settings(
            homeCurrency: 'USD',
            reminder: ReminderEvery.quarter,
          ),
          goal: Goal(amount: 500, currency: 'USD'),
          entries: [_usd(DateTime(2026, 11, 1), 1)],
        ),
      );
      expect(s.data.goal, Goal(amount: 500, currency: 'USD'));
      expect(s.settings.reminder, ReminderEvery.quarter);
      expect(s.settings.lockApp, isTrue);
      expect(fake.scheduled.last, DateTime(2027, 2, 1, 10));
    });
  });

  group('goal progress', () {
    final today = DateTime(2026, 12, 14);

    test('from the latest entry, in the goal currency', () {
      final goal = Goal(amount: 2000, currency: 'EUR');
      final p = goalProgress(goal, [
        _usd(DateTime(2026, 10, 1), 540),
        _usd(DateTime(2026, 11, 1), 1080),
      ], today)!;
      expect(p.asOf, DateTime(2026, 11, 1));
      // 1,080 USD at 1.08 is 1,000 EUR.
      expect(p.net, closeTo(1000, 1e-9));
      expect(p.fraction, closeTo(0.5, 1e-9));
      expect(p.toGo, closeTo(1000, 1e-9));
      expect(p.reached, isFalse);
      expect(p.perMonth, isNull);
    });

    test('skips entries with no rate for the goal currency', () {
      final p = goalProgress(Goal(amount: 100, currency: 'USD'), [
        _usd(DateTime(2026, 10, 1), 40),
        entry(DateTime(2026, 11, 1), const [
          Item(name: 'Cash', currency: 'CHF', value: 1),
        ]),
      ], today)!;
      expect(p.asOf, DateTime(2026, 10, 1));
      expect(
        goalProgress(Goal(amount: 100, currency: 'JPY'), [
          _usd(DateTime(2026, 10, 1), 40),
        ], today),
        isNull,
      );
      expect(goalProgress(Goal(amount: 1, currency: 'USD'), [], today), isNull);
    });

    test('reached, and no progress below zero', () {
      final reached = goalProgress(Goal(amount: 100, currency: 'USD'), [
        _usd(DateTime(2026, 10, 1), 150),
      ], today)!;
      expect(reached.reached, isTrue);
      expect(reached.fraction, 1);
      expect(reached.toGo, 0);

      final inDebt = goalProgress(Goal(amount: 100, currency: 'USD'), [
        entry(DateTime(2026, 10, 1), const [
          Item(name: 'Loan', currency: 'USD', value: 50, type: AssetClass.loan),
        ]),
      ], today)!;
      expect(inDebt.net, -50);
      expect(inDebt.fraction, 0);
      expect(inDebt.toGo, 150);
    });

    test('what to add each month to reach it by its date', () {
      GoalProgress at(DateTime by, {double net = 400}) => goalProgress(
        Goal(amount: 1000, currency: 'USD', by: by),
        [_usd(DateTime(2026, 12, 1), net)],
        today,
      )!;
      // December counts, so 15 Dec to 31 Mar is 4 months.
      expect(at(DateTime(2027, 3, 31)).monthsLeft, 4);
      expect(at(DateTime(2027, 3, 31)).perMonth, 150);
      // 10 Mar is before the 14th, so March doesn't count.
      expect(at(DateTime(2027, 3, 10)).monthsLeft, 3);
      expect(at(DateTime(2026, 12, 20)).monthsLeft, 1);
      expect(at(DateTime(2026, 12, 14)).monthsLeft, 1);

      final passed = at(DateTime(2026, 12, 1));
      expect(passed.monthsLeft, 0);
      expect(passed.perMonth, isNull);
      expect(passed.missedDate, isTrue);

      final done = at(DateTime(2026, 12, 1), net: 2000);
      expect(done.missedDate, isFalse);
      expect(done.perMonth, isNull);
    });

    test('the app saves the goal as a change to back up', () async {
      final s = makeState(
        data: AppData(
          settings: const Settings(homeCurrency: 'USD'),
          entries: [_usd(DateTime(2026, 12, 1), 250)],
        ),
      );
      await s.init();
      expect(s.goalProgressNow, isNull);
      await s.setGoal(Goal(amount: 1000, currency: 'USD'));
      expect(s.data.goal, Goal(amount: 1000, currency: 'USD'));
      expect(s.goalProgressNow!.fraction, 0.25);
      expect(s.data.needsBackup, isTrue);
      final saved = await s.storage.load();
      expect(saved!.goal, Goal(amount: 1000, currency: 'USD'));
      await s.setGoal(null);
      expect(s.data.goal, isNull);
    });
  });
}
