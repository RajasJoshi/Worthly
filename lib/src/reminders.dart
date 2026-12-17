// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Reminders to log balances: when one is due, and the system notification
/// that says so on platforms that can schedule one.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'model.dart';

/// How often to be reminded to log balances, counted from the last entry.
enum ReminderEvery {
  off('off', 'Off'),
  week('week', 'Every week'),
  month('month', 'Every month'),
  quarter('quarter', 'Every 3 months');

  const ReminderEvery(this.id, this.label);

  /// Stored in the data file.
  final String id;
  final String label;

  static ReminderEvery? fromId(Object? id) {
    for (final r in values) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// "a week", "a month" or "3 months", for sentences such as "It has
  /// been over a month since your last entry".
  String get span => switch (this) {
    ReminderEvery.off => '',
    ReminderEvery.week => 'a week',
    ReminderEvery.month => 'a month',
    ReminderEvery.quarter => '3 months',
  };

  /// The day a reminder is due after an entry on [last]. A month after
  /// 31 Jan is the last day of February. Null when off.
  DateTime? dueAfter(DateTime last) {
    final d = dateOnly(last);
    return switch (this) {
      ReminderEvery.off => null,
      ReminderEvery.week => DateTime(d.year, d.month, d.day + 7),
      ReminderEvery.month => _addMonths(d, 1),
      ReminderEvery.quarter => _addMonths(d, 3),
    };
  }
}

DateTime _addMonths(DateTime d, int months) {
  final firstOfTarget = DateTime(d.year, d.month + months);
  final lastDay = DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
  return DateTime(
    firstOfTarget.year,
    firstOfTarget.month,
    d.day > lastDay ? lastDay : d.day,
  );
}

/// The hour of the day notifications are sent at, in local time.
const reminderHour = 10;

/// When the next reminder notification should arrive, or null for none.
///
/// It comes at [reminderHour] on the day the reminder is due. If that time
/// has passed (the reminder is already due), the next one comes a week from
/// today, so an overdue reminder nudges again gently rather than every
/// time the app opens.
DateTime? nextReminderAt({
  required ReminderEvery every,
  required DateTime? lastEntry,
  required DateTime now,
}) {
  if (lastEntry == null) return null;
  final due = every.dueAfter(lastEntry);
  if (due == null) return null;
  final at = DateTime(due.year, due.month, due.day, reminderHour);
  if (at.isAfter(now)) return at;
  return DateTime(now.year, now.month, now.day + 7, reminderHour);
}

/// Words of a reminder notification. They never include amounts, because
/// a notification can show on the lock screen.
({String title, String body}) reminderText(ReminderEvery every) => (
  title: 'Time to log your balances',
  body: every == ReminderEvery.off
      ? 'Add an entry in Worthly.'
      : 'It has been ${every.span} since your last entry in Worthly.',
);

/// Whether the system lets Worthly show notifications.
enum NotificationAccess {
  /// Notifications can be shown.
  allowed,

  /// The user turned them off, or hasn't allowed them yet (Android 13 and
  /// later ask first).
  off,

  /// This platform can't schedule notifications, so reminders only show
  /// in the app.
  unsupported,
}

/// Schedules the reminder notification with the operating system. Kept
/// behind an interface so tests can replace it.
abstract class ReminderScheduler {
  /// Whether this platform can schedule a notification while the app is
  /// closed. Reminders still show in the app where it can't.
  bool get supported;

  Future<NotificationAccess> access();

  /// Asks the user to allow notifications: the system's question the first
  /// time, its settings page after that.
  Future<NotificationAccess> requestAccess();

  /// Sets the one reminder notification to arrive at [at], replacing any
  /// earlier one. Null cancels it.
  Future<void> schedule(DateTime? at, {String title, String body});
}

/// Android's alarm and notification services, through the app's own code
/// (see ReminderNotifier.kt). Other platforms only show the reminder in
/// the app.
class SystemReminders implements ReminderScheduler {
  SystemReminders({bool? android}) : _android = android ?? Platform.isAndroid;

  final bool _android;

  static const _channel = MethodChannel(
    'io.github.rajasjoshi.worthly/reminders',
  );

  @override
  bool get supported => _android;

  @override
  Future<NotificationAccess> access() => _ask('access');

  @override
  Future<NotificationAccess> requestAccess() => _ask('requestAccess');

  Future<NotificationAccess> _ask(String method) async {
    if (!_android) return NotificationAccess.unsupported;
    try {
      final r = await _channel.invokeMethod<String>(method);
      return r == 'allowed'
          ? NotificationAccess.allowed
          : NotificationAccess.off;
    } on PlatformException {
      return NotificationAccess.off;
    } on MissingPluginException {
      return NotificationAccess.unsupported;
    }
  }

  @override
  Future<void> schedule(
    DateTime? at, {
    String title = '',
    String body = '',
  }) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('schedule', {
        'at': at?.millisecondsSinceEpoch,
        'title': title,
        'body': body,
      });
    } on PlatformException {
      // The in-app reminder still shows.
    } on MissingPluginException {
      // Same.
    }
  }
}
