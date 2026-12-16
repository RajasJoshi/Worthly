// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show pumpApp, sample;

const phone = Size(400, 860);

/// Opens New entry from the Log's button.
Future<void> openNewEntry(WidgetTester tester) async {
  await tester.tap(find.text('New entry').last);
  await tester.pumpAndSettle();
}

void main() {
  group('phone entry', () {
    testWidgets('values are typed on each row, Next moves down', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      // The items of the last entry, each with its value in a field.
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      expect(find.text(r'was $1,100'), findsOneWidget);

      await tester.enterText(fields.at(0), '1210');
      await tester.pumpAndSettle();
      // Cash grew from 1,100 to 1,210.
      expect(find.text(r'was $1,100 · +$110 (+10.0%)'), findsOneWidget);

      // Next goes to the following row's value.
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final second = tester.widget<TextField>(fields.at(1));
      expect(second.focusNode!.hasFocus, isTrue);
      await tester.enterText(fields.at(1), '900');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final third = tester.widget<TextField>(fields.at(2));
      expect(third.focusNode!.hasFocus, isTrue);
      // The last row's key is Done, which closes the keyboard.
      expect(third.textInputAction, TextInputAction.done);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(third.focusNode!.hasFocus, isFalse);

      await tester.ensureVisible(find.text('Save entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save entry'));
      await tester.pumpAndSettle();
      final saved = state.entries.last.items;
      expect(saved.firstWhere((i) => i.name == 'Cash').value, 1210);
      expect(saved.firstWhere((i) => i.name == 'Savings').value, 900);
      expect(saved.firstWhere((i) => i.name == 'Card').value, 200);
    });

    testWidgets('a debt shows its change without a percentage', (tester) async {
      await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      await tester.enterText(find.byType(TextField).at(2), '150');
      await tester.pumpAndSettle();
      // The card balance went down by 50, which is good news.
      expect(find.text(r'was $200 · +$50'), findsOneWidget);
    });

    testWidgets('hidden amounts hide the fields and the change', (
      tester,
    ) async {
      await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField).first);
      expect(field.obscureText, isTrue);
      expect(find.textContaining(r'$1,100'), findsNothing);
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('tapping the name still edits name, currency and type', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      expect(find.text('Edit item'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Savings').last,
        'Euro savings',
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Euro savings'), findsOneWidget);
      await tester.ensureVisible(find.text('Save entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save entry'));
      await tester.pumpAndSettle();
      expect(
        state.entries.last.items.map((i) => i.name),
        containsAll(['Cash', 'Euro savings', 'Card']),
      );
    });
  });
}
