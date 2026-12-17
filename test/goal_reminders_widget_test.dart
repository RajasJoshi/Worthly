// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/reminders.dart';
import 'package:worthly/src/ui/app.dart';

import 'helpers.dart';
import 'reminder_fakes.dart';

const phone = Size(400, 860);
const computer = Size(1280, 860);

AppData _data({Goal? goal, ReminderEvery reminder = ReminderEvery.month}) =>
    AppData(
      settings: Settings(homeCurrency: 'USD', reminder: reminder),
      goal: goal,
      entries: [
        entry(DateTime(2026, 11, 20), const [
          Item(name: 'Cash', currency: 'USD', value: 2500),
        ], id: 'a'),
      ],
    );

Future<AppState> _pump(
  WidgetTester tester, {
  AppData? data,
  Size size = phone,
  FakeReminders? reminders,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = makeReminderState(
    data: data ?? _data(),
    reminders: reminders ?? FakeReminders(),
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
  group('goal', () {
    for (final size in [phone, computer]) {
      testWidgets('set from Settings, shown on the Log (${size.width})', (
        tester,
      ) async {
        final state = await _pump(tester, size: size);
        expect(find.text('Goal'), findsNothing);
        await _openSettings(tester);
        expect(find.textContaining('Not set.'), findsOneWidget);
        await tester.tap(find.text('Net worth goal'));
        await tester.pumpAndSettle();
        expect(find.text('Set a goal'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, '10,000');
        await tester.tap(find.text('Save goal'));
        await tester.pumpAndSettle();
        expect(state.data.goal, Goal(amount: 10000, currency: 'USD'));
        expect(find.text('\$10,000'), findsOneWidget);

        await tester.tap(find.text('Log').last);
        await tester.pumpAndSettle();
        await _scrollTo(tester, find.textContaining('of the way there'));
        expect(
          find.text('25% of the way there, with \$7,500 to go.'),
          findsOneWidget,
        );
        expect(find.text('From your entry on 20 Nov 2026.'), findsOneWidget);
      });
    }

    testWidgets('an amount of zero is refused', (tester) async {
      final state = await _pump(tester);
      await _openSettings(tester);
      await tester.tap(find.text('Net worth goal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '0');
      await tester.tap(find.text('Save goal'));
      await tester.pumpAndSettle();
      expect(find.text('Type an amount above zero.'), findsOneWidget);
      expect(state.data.goal, isNull);
    });

    testWidgets('a date shows what to add each month', (tester) async {
      await _pump(
        tester,
        data: _data(
          goal: Goal(amount: 10000, currency: 'USD', by: DateTime(2027, 6, 30)),
        ),
      );
      await _scrollTo(tester, find.textContaining('a month until'));
      // 7,500 to go over 7 months, December to June.
      expect(
        find.text('That is about \$1,071 a month until 30 Jun 2027.'),
        findsOneWidget,
      );
      expect(find.text('\$10,000 by 30 Jun 2027'), findsOneWidget);
    });

    testWidgets('a passed date says so', (tester) async {
      await _pump(
        tester,
        data: _data(
          goal: Goal(amount: 10000, currency: 'USD', by: DateTime(2026, 12, 1)),
        ),
      );
      await _scrollTo(tester, find.textContaining('has passed'));
      expect(find.textContaining('1 Dec 2026, has passed'), findsOneWidget);
    });

    testWidgets('a reached goal says so', (tester) async {
      await _pump(
        tester,
        data: _data(goal: Goal(amount: 2000, currency: 'USD')),
      );
      await _scrollTo(tester, find.text('You reached your goal. Well done!'));
      expect(find.text('You reached your goal. Well done!'), findsOneWidget);
    });

    testWidgets('the progress bar reads its percentage', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        data: _data(goal: Goal(amount: 10000, currency: 'USD')),
      );
      await _scrollTo(tester, find.byType(LinearProgressIndicator));
      expect(
        tester.getSemantics(find.byType(LinearProgressIndicator)),
        matchesSemantics(label: 'Progress towards your goal', value: '25%'),
      );
      semantics.dispose();
    });

    testWidgets('hidden amounts hide the goal and its progress', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final state = await _pump(
        tester,
        data: _data(goal: Goal(amount: 10000, currency: 'USD')),
      );
      state.toggleHidden();
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.textContaining('Progress is hidden'));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('25%'), findsNothing);
      expect(find.textContaining('\$10,000'), findsNothing);
      // Screen readers say "hidden" for the amount.
      expect(find.bySemanticsLabel('hidden'), findsWidgets);
      semantics.dispose();
    });

    testWidgets('no rate for the goal currency yet', (tester) async {
      await _pump(
        tester,
        data: _data(goal: Goal(amount: 1e6, currency: 'JPY')),
      );
      await _scrollTo(tester, find.textContaining('Progress shows once'));
      expect(
        find.text(
          'Progress shows once an entry has a rate for the Japanese yen.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('edit and remove from the Log', (tester) async {
      final state = await _pump(
        tester,
        data: _data(goal: Goal(amount: 10000, currency: 'USD')),
      );
      await _scrollTo(tester, find.text('Edit goal'));
      await tester.tap(find.text('Edit goal'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '10000'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '5000');
      await tester.tap(find.text('Save goal'));
      await tester.pumpAndSettle();
      expect(state.data.goal!.amount, 5000);
      expect(find.text('50% of the way there, with \$2,500 to go.'), findsOne);

      await tester.tap(find.text('Edit goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove goal'));
      await tester.pumpAndSettle();
      expect(state.data.goal, isNull);
      expect(find.text('Edit goal'), findsNothing);
    });
  });

  group('reminder setting', () {
    Future<void> pick(WidgetTester tester, String label) async {
      await _scrollTo(tester, find.text('Remind me to log'));
      await tester.tap(find.text('Remind me to log'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('picks how often, and says a notification comes', (
      tester,
    ) async {
      final fake = FakeReminders();
      final state = await _pump(tester, reminders: fake);
      await _openSettings(tester);
      await _scrollTo(tester, find.text('Remind me to log'));
      expect(
        find.textContaining('Every month. Sends a notification'),
        findsOne,
      );
      await pick(tester, 'Every week');
      expect(state.settings.reminder, ReminderEvery.week);
      expect(fake.scheduled.last, DateTime(2026, 12, 21, 10));
      expect(find.textContaining('Every week. Sends a notification'), findsOne);
      await pick(tester, 'Off');
      expect(state.settings.reminder, ReminderEvery.off);
      expect(find.text('Off.'), findsOneWidget);
    });

    testWidgets('where notifications are off, offers to allow them', (
      tester,
    ) async {
      final fake = FakeReminders(
        accessNow: NotificationAccess.off,
        answer: NotificationAccess.off,
      );
      final state = await _pump(tester, reminders: fake);
      await _openSettings(tester);
      await _scrollTo(tester, find.text('Remind me to log'));
      expect(find.textContaining('Notifications are off'), findsOneWidget);
      expect(find.textContaining('Shows a reminder in the app'), findsOne);
      fake.answer = NotificationAccess.allowed;
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(fake.requests, 1);
      expect(state.notificationAccess, NotificationAccess.allowed);
      expect(find.textContaining('Notifications are off'), findsNothing);
    });

    testWidgets('on a computer, the reminder shows in the app only', (
      tester,
    ) async {
      await _pump(
        tester,
        size: computer,
        reminders: FakeReminders(supported: false),
      );
      await _openSettings(tester);
      await _scrollTo(tester, find.text('Remind me to log'));
      expect(
        find.text(
          'Every month. Shows a reminder in the app a month after your '
          'last entry.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Notifications are off'), findsNothing);
    });

    testWidgets('the Log notice follows the choice', (tester) async {
      await _pump(tester, data: _data(reminder: ReminderEvery.week));
      expect(
        find.text(
          'It has been over a week since your last entry, on 20 Nov 2026.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the choice is read as selected', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _openSettings(tester);
      await _scrollTo(tester, find.text('Remind me to log'));
      await tester.tap(find.text('Remind me to log'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text('Every month')),
        isSemantics(isSelected: true, isInMutuallyExclusiveGroup: true),
      );
      expect(
        tester.getSemantics(find.text('Every week')),
        isSemantics(isSelected: false),
      );
      semantics.dispose();
    });
  });

  group('large text', () {
    final fonts = Platform.environment['FLUTTER_ROOT'] == null
        ? null
        : '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final haveFonts =
        fonts != null && File('$fonts/Roboto-Regular.ttf').existsSync();

    setUpAll(() async {
      if (!haveFonts) return;
      ByteData bytes(String file) =>
          ByteData.sublistView(File('$fonts/$file').readAsBytesSync());
      final roboto = FontLoader('Roboto');
      for (final w in ['Regular', 'Medium', 'Bold']) {
        roboto.addFont(Future.value(bytes('Roboto-$w.ttf')));
      }
      await roboto.load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(Future.value(bytes('MaterialIcons-Regular.otf')))).load();
    });

    for (final (name, size) in [
      ('phone', const Size(360, 780)),
      ('computer', computer),
    ]) {
      testWidgets('nothing overflows at 200% on a $name', (tester) async {
        final problems = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) =>
            problems.add(d.exceptionAsString().split('\n').first);
        addTearDown(() => FlutterError.onError = old);
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await _pump(
          tester,
          size: size,
          reminders: FakeReminders(accessNow: NotificationAccess.off),
          data: AppData(
            settings: const Settings(homeCurrency: 'INR'),
            goal: Goal(
              amount: 123456789,
              currency: 'INR',
              by: DateTime(2035, 12, 31),
            ),
            entries: [
              entry(DateTime(2026, 11, 20), const [
                Item(name: 'Savings', currency: 'INR', value: 2750000),
              ]),
            ],
          ),
        );
        await _scrollTo(tester, find.textContaining('a month until'));
        await _openSettings(tester);
        await _scrollTo(tester, find.textContaining('Notifications are off'));
        await tester.ensureVisible(find.text('Remind me to log'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remind me to log'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Every 3 months'));
        await tester.pumpAndSettle();
        await _scrollTo(tester, find.text('Net worth goal'));
        await tester.tap(find.text('Net worth goal'));
        await tester.pumpAndSettle();
        FlutterError.onError = old;
        expect(problems, isEmpty);
        expect(find.text('Edit goal'), findsOneWidget);
      }, skip: !haveFonts);
    }
  });
}
