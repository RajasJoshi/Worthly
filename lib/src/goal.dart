// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// A net worth goal and how close the latest entry is to it.
library;

import 'calc.dart';
import 'model.dart';

/// The net worth the user is aiming for, in [currency], and optionally the
/// date they want to reach it by.
class Goal {
  Goal({required this.amount, required this.currency, DateTime? by})
    : by = by == null ? null : dateOnly(by);

  /// Always more than zero.
  final double amount;

  /// ISO 4217 code. Progress is worked out in this currency, so a later
  /// change of home currency doesn't move the goal.
  final String currency;

  /// The date to reach it by, if the user gave one.
  final DateTime? by;

  Map<String, dynamic> toJson() => {
    'amount': amount,
    'currency': currency,
    if (by != null) 'by': formatIsoDate(by!),
  };

  /// Null for anything that isn't a usable goal, so a damaged goal never
  /// stops the rest of the file from opening. A date that can't be read is
  /// dropped and the goal kept.
  static Goal? fromJson(Object? j) {
    if (j is! Map) return null;
    final amount = j['amount'];
    final currency = j['currency'];
    if (amount is! num || !amount.isFinite || amount <= 0) return null;
    if (currency is! String || !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      return null;
    }
    final by = j['by'];
    return Goal(
      amount: amount.toDouble(),
      currency: currency,
      by: by is String ? DateTime.tryParse(by) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Goal &&
      other.amount == amount &&
      other.currency == currency &&
      other.by == by;

  @override
  int get hashCode => Object.hash(amount, currency, by);
}

/// How far the latest entry with a total is from [Goal.amount].
class GoalProgress {
  const GoalProgress({
    required this.goal,
    required this.asOf,
    required this.net,
    required this.today,
  });

  final Goal goal;

  /// The date of the entry the progress is read from.
  final DateTime asOf;

  /// Net worth on [asOf], in the goal's currency.
  final double net;
  final DateTime today;

  bool get reached => net >= goal.amount;

  /// From 0 to 1. A net worth of zero or less is no progress.
  double get fraction => (net / goal.amount).clamp(0.0, 1.0);

  /// What is still missing. Zero once reached.
  double get toGo => reached ? 0 : goal.amount - net;

  /// Whole months from today to [Goal.by], counting the month of the goal
  /// date: 3 on 15 Jan for a goal on 31 Mar. Null without a date, and zero
  /// once the date has passed.
  int? get monthsLeft {
    final by = goal.by;
    if (by == null) return null;
    if (by.isBefore(today)) return 0;
    final months = (by.year - today.year) * 12 + by.month - today.month;
    // Today's month counts too, unless the goal date is in it.
    return months + (by.day >= today.day ? 1 : 0);
  }

  /// What to add each month, on average, to reach the goal by its date.
  /// Null without a date, once reached, or once the date has passed.
  double? get perMonth {
    final m = monthsLeft;
    if (m == null || m == 0 || reached) return null;
    return toGo / m;
  }

  /// True when the goal has a date, it has passed, and the goal wasn't
  /// reached.
  bool get missedDate =>
      !reached && goal.by != null && goal.by!.isBefore(today);
}

/// Progress towards [goal] at the latest entry that has a total in the
/// goal's currency. Null when no entry has one, such as when every entry
/// lacks a rate for that currency.
GoalProgress? goalProgress(Goal goal, List<Entry> entries, DateTime today) {
  for (var i = entries.length - 1; i >= 0; i--) {
    final net = entryNet(entries[i], goal.currency);
    if (net != null) {
      return GoalProgress(
        goal: goal,
        asOf: entries[i].date,
        net: net,
        today: dateOnly(today),
      );
    }
  }
  return null;
}
