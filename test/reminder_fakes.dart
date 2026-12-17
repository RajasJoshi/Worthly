// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/reminders.dart';
import 'package:worthly/src/storage.dart';

import 'helpers.dart';

/// Records what the app asks of the system's notifications.
class FakeReminders implements ReminderScheduler {
  FakeReminders({
    this.supported = true,
    this.accessNow = NotificationAccess.allowed,
    this.answer = NotificationAccess.allowed,
  });

  @override
  bool supported;

  /// What [access] answers.
  NotificationAccess accessNow;

  /// What the user answers when asked to allow notifications.
  NotificationAccess answer;

  int requests = 0;

  /// Every time passed to [schedule], in order.
  final scheduled = <DateTime?>[];
  String? lastTitle, lastBody;

  @override
  Future<NotificationAccess> access() async => accessNow;

  @override
  Future<NotificationAccess> requestAccess() async {
    requests++;
    accessNow = answer;
    return answer;
  }

  @override
  Future<void> schedule(
    DateTime? at, {
    String title = '',
    String body = '',
  }) async {
    scheduled.add(at);
    lastTitle = title;
    lastBody = body;
  }
}

/// Like [makeState], with reminders and a clock the test can move.
AppState makeReminderState({
  AppData? data,
  required FakeReminders reminders,
  DateTime Function()? clock,
  FakeDevice? device,
}) => AppState(
  storage: MemoryStorage(data),
  rates: RateSource(client: fakeRates()),
  device: device ?? FakeDevice(),
  reminders: reminders,
  clock: clock ?? () => DateTime(2026, 12, 14, 10),
);
