// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';
import 'package:worthly/src/ui/entry_page.dart';

import 'widget_test.dart' show editFirstEntry, pumpApp, sample;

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
      // The items of the last entry, each with its value in a field, and
      // the money added under them.
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(4));
      expect(find.text(r'was $1,100'), findsOneWidget);

      await tester.enterText(fields.at(0), '1210');
      await tester.pumpAndSettle();
      // Cash grew from 1,100 to 1,210.
      expect(find.text(r'was $1,100'), findsOneWidget);
      expect(find.text(r'+$110 (+10.0%)'), findsOneWidget);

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
      expect(find.text(r'was $200'), findsOneWidget);
      expect(find.text(r'+$50'), findsOneWidget);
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

  group('leaving an entry', () {
    testWidgets('an unchanged entry closes without asking', (tester) async {
      await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard this entry?'), findsNothing);
      expect(find.byType(EntryPage), findsNothing);
    });

    testWidgets('a changed entry asks, and Keep editing keeps it', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      await tester.enterText(find.byType(TextField).first, '1300');
      await tester.pumpAndSettle();

      // The back button or gesture.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard this entry?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('New entry'), findsOneWidget);
      expect(find.text('1300'), findsOneWidget);

      // Cancel asks too, and Discard leaves without saving.
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard this entry?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryPage), findsNothing);
      expect(state.entries, hasLength(2));
    });

    testWidgets("saving and deleting don't ask", (tester) async {
      final state = await pumpApp(tester, data: sample());
      await editFirstEntry(tester);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Cash'), 'Wallet');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Discard your changes?'), findsNothing);
      expect(state.entries.last.items.first.name, 'Wallet');

      await editFirstEntry(tester);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Wallet'), 'Cash');
      await tester.tap(find.text('Delete entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Discard your changes?'), findsNothing);
      expect(state.entries, hasLength(1));
    });

    testWidgets('typed rates count as a change', (tester) async {
      await pumpApp(tester, data: sample());
      await editFirstEntry(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit rates'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '1.2');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard your changes?'), findsOneWidget);
      expect(
        find.text('Your changes to the entry for 1 Nov 2026 will be lost.'),
        findsOneWidget,
      );
    });
  });

  group('screen readers', () {
    testWidgets('entry controls carry the item name on computers', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, data: sample());
      await editFirstEntry(tester);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Name of item 1'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Currency of Cash')), findsOne);
      expect(find.bySemanticsLabel('Value of Cash'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Type of Cash')), findsOneWidget);
      expect(find.byTooltip('Remove Cash'), findsOneWidget);
      expect(find.byTooltip('Remove Savings'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('and on phones', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      expect(find.bySemanticsLabel('Value of Savings'), findsOneWidget);
      expect(find.byTooltip('Remove Savings'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Savings')),
        isSemantics(
          label: 'Savings\nEUR · Other assets\nwas €1,000',
          isButton: true,
          hasTapAction: true,
          onTapHint: 'edit name, currency and type',
        ),
      );
      semantics.dispose();
    });

    testWidgets('hidden amounts are read as "hidden"', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, data: sample());
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.pumpAndSettle();
      expect(find.text(mask), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(mask)), findsNothing);
      expect(find.bySemanticsLabel('hidden'), findsWidgets);
      expect(
        find.bySemanticsLabel(RegExp('Owned hidden · owed hidden')),
        findsWidgets,
      );
      expect(
        find.bySemanticsLabel(
          RegExp('Net worth chart, 2 entries, from hidden'),
        ),
        findsOne,
      );

      await tester.tap(find.text('Breakdown').first);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(mask)), findsNothing);
      expect(find.bySemanticsLabel(RegExp('hidden')), findsWidgets);
      semantics.dispose();
    });

    testWidgets(
      'a save error is read out and goes to the field to fix',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final announced = <String>[];
        tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<Object?>(
              SystemChannels.accessibility,
              (message) async {
                final m = message! as Map<Object?, Object?>;
                if (m['type'] == 'announce') {
                  announced.add(
                    (m['data']! as Map<Object?, Object?>)['message']! as String,
                  );
                }
                return null;
              },
            );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<Object?>(
                SystemChannels.accessibility,
                null,
              ),
        );
        await pumpApp(tester, data: sample());
        await editFirstEntry(tester);
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Savings'), '');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle();

        const message = 'Give each item a name.';
        expect(find.text(message), findsOneWidget);
        // A live region, which Android reads when it appears. Other systems
        // are sent the message to read.
        expect(
          tester.getSemantics(find.text(message)),
          isSemantics(label: message, isLiveRegion: true),
        );
        if (defaultTargetPlatform == TargetPlatform.android) {
          expect(announced, isEmpty);
        } else {
          expect(announced, [message]);
        }
        // The empty name field has the focus.
        final focused = FocusManager.instance.primaryFocus!.context!;
        final field = focused.findAncestorWidgetOfExactType<TextField>()!;
        expect(field.controller!.text, isEmpty);
        expect(field.focusNode, isNotNull);
        semantics.dispose();
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.windows,
      }),
    );

    testWidgets('Log notices are live regions', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, data: sample());
      // The monthly reminder.
      final node = tester.getSemantics(
        find.textContaining('over a month since your last entry'),
      );
      var n = node;
      var live = false;
      while (true) {
        if (n.getSemanticsData().flagsCollection.isLiveRegion) live = true;
        final p = n.parent;
        if (p == null || live) break;
        n = p;
      }
      expect(live, isTrue);
      semantics.dispose();
    });
  });

  group('money added', () {
    Finder addedField() => find.widgetWithText(TextField, 'Optional');

    Future<void> save(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('splits the change into money added and growth', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      expect(find.text('Money added'), findsWidgets);
      await tester.enterText(addedField(), '300');
      await tester.pumpAndSettle();
      // Net worth went from $2,000 to $1,980 at the new rates, so with
      // $300 added, growth was −$320, on $2,000 plus half of $300.
      expect(find.text(r'+$300'), findsOneWidget);
      expect(find.text('· Growth'), findsOneWidget);
      expect(
        find.text('$minus\$320 (${formatPercent(-320 / 2150 * 100)})'),
        findsOneWidget,
      );
      await save(tester, 'Save entry');
      expect(state.entries.last.added, const MoneyAdded(300, 'USD'));
    });

    testWidgets('money taken out is typed with a minus sign on phones', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: sample(), size: phone);
      await openNewEntry(tester);
      await tester.ensureVisible(addedField());
      await tester.enterText(addedField(), '-2000');
      await tester.pumpAndSettle();
      await save(tester, 'Save entry');
      expect(state.entries.last.added, const MoneyAdded(-2000, 'USD'));
    });

    testWidgets('a currency can be picked for it', (tester) async {
      final semantics = tester.ensureSemantics();
      final state = await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      await tester.enterText(addedField(), '100');
      final currency = find.bySemanticsLabel(
        RegExp('^Currency of money added'),
      );
      await tester.ensureVisible(currency);
      await tester.pumpAndSettle();
      await tester.tap(currency);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('EUR').last);
      await tester.pumpAndSettle();
      await save(tester, 'Save entry');
      expect(state.entries.last.added, const MoneyAdded(100, 'EUR'));
      semantics.dispose();
    });

    testWidgets('left empty, the entry has none and shows nothing new', (
      tester,
    ) async {
      final state = await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      expect(find.text('· Growth'), findsNothing);
      await save(tester, 'Save entry');
      expect(state.entries.last.added, isNull);
      expect(state.entries.last.toJson().containsKey('added'), isFalse);
    });

    testWidgets('something that isn\'t a number is not saved', (tester) async {
      final state = await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      await tester.enterText(addedField(), '5-3');
      await tester.pumpAndSettle();
      await save(tester, 'Save entry');
      expect(find.textContaining('Enter the money added'), findsOneWidget);
      expect(state.entries, hasLength(2));
    });

    testWidgets('editing shows it, and clearing it removes it', (tester) async {
      final data = sample();
      final withAdded = AppData(
        settings: data.settings,
        entries: [
          data.entries.first,
          data.entries.last.copyWith(added: const MoneyAdded(250, 'EUR')),
        ],
      );
      final state = await pumpApp(tester, data: withAdded);
      await editFirstEntry(tester);
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(addedField());
      expect(field.controller!.text, '250');
      await tester.enterText(addedField(), '');
      await tester.pumpAndSettle();
      await save(tester, 'Save changes');
      expect(state.entries.last.added, isNull);
    });

    testWidgets('the first entry has no money added field', (tester) async {
      await pumpApp(tester, data: sample());
      // The oldest entry is the last row of the table.
      await tester.ensureVisible(find.text('Edit').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit').last);
      await tester.pumpAndSettle();
      expect(find.text('Edit entry'), findsOneWidget);
      expect(addedField(), findsNothing);
      expect(find.text('Money added'), findsNothing);
    });

    testWidgets('typing it counts as a change', (tester) async {
      await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      await tester.enterText(addedField(), '10');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard this entry?'), findsOneWidget);
    });

    testWidgets('hidden amounts hide it, and it has a spoken name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, data: sample());
      await openNewEntry(tester);
      await tester.enterText(addedField(), '300');
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(addedField()).obscureText, isTrue);
      expect(find.text(r'+$300'), findsNothing);
      expect(
        find.bySemanticsLabel('Money added since 1 Nov 2026'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });
}
