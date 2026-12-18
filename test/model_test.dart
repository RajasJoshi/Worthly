// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:worthly/src/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('app data survives a JSON round trip', () {
    final data = AppData(
      settings: const Settings(homeCurrency: 'INR', lockApp: true),
      entries: [
        entry(DateTime(2026, 2, 1), const [
          Item(name: 'Loan', currency: 'USD', value: 5, owed: true),
        ]),
        entry(DateTime(2026, 1, 1), const [
          Item(name: 'Cash', currency: 'EUR', value: 10),
        ]),
      ],
      changedAt: DateTime.utc(2026, 2, 1, 12),
    );
    final back = AppData.fromJson(
      jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
    );
    expect(back.settings.homeCurrency, 'INR');
    expect(back.settings.lockApp, isTrue);
    expect(back.entries.map((e) => e.date), [
      DateTime(2026, 1, 1),
      DateTime(2026, 2, 1),
    ]);
    expect(back.entries.last.items.single.owed, isTrue);
    expect(back.entries.first.rates.unit('EUR'), 1.08);
    expect(
      back.changedAt!.isAtSameMomentAs(DateTime.utc(2026, 2, 1, 12)),
      isTrue,
    );
  });

  test('items keep their type, and 1.0 items get Other', () {
    const fund = Item(
      name: 'Fund',
      currency: 'USD',
      value: 1,
      type: AssetClass.stocks,
    );
    final json = fund.toJson();
    expect(json['type'], 'stocks');
    expect(json.containsKey('owed'), isFalse);
    expect(Item.fromJson(json), fund);

    const card = Item(
      name: 'Card',
      currency: 'USD',
      value: 1,
      type: AssetClass.card,
    );
    expect(card.owed, isTrue);
    // Still written for Worthly 1.0, which reads only "owed".
    expect(card.toJson()['owed'], isTrue);

    final old = Item.fromJson({'name': 'A', 'currency': 'USD', 'value': 1});
    expect(old.type, AssetClass.otherAsset);
    final oldDebt = Item.fromJson({
      'name': 'B',
      'currency': 'USD',
      'value': 1,
      'owed': true,
    });
    expect(oldDebt.type, AssetClass.otherDebt);
  });

  test('an unknown or contradicting type never flips the sign', () {
    final future = Item.fromJson({
      'name': 'A',
      'currency': 'USD',
      'value': 1,
      'owed': true,
      'type': 'bnpl',
    });
    expect(future.type, AssetClass.otherDebt);
    final mixed = Item.fromJson({
      'name': 'A',
      'currency': 'USD',
      'value': 1,
      'type': 'mortgage',
    });
    expect(mixed.owed, isFalse);
    expect(mixed.type, AssetClass.otherAsset);
  });

  test('a 1.0 file loads with every item as Other', () {
    const v1 = {
      'format': 'worthly',
      'version': 1,
      'settings': {'homeCurrency': 'INR'},
      'entries': [
        {
          'id': 'a',
          'date': '2026-11-01',
          'rates': {'base': 'INR', 'values': <String, Object?>{}},
          'items': [
            {'name': 'Bank', 'currency': 'INR', 'value': 1000},
            {'name': 'Loan', 'currency': 'INR', 'value': 400, 'owed': true},
          ],
        },
      ],
    };
    final data = AppData.fromJson(
      jsonDecode(jsonEncode(v1)) as Map<String, dynamic>,
    );
    expect(data.entries.single.items.map((i) => i.type), [
      AssetClass.otherAsset,
      AssetClass.otherDebt,
    ]);
  });

  test('account types round-trip and set the broad type', () {
    final fd = Item.ofKind(
      name: 'HDFC FD',
      currency: 'INR',
      value: 100000,
      kind: AccountKind.fromId('in-fd')!,
    );
    expect(fd.type, AssetClass.cash);
    expect(fd.typeLabel, 'Fixed deposit');
    final json = fd.toJson();
    expect(json['kind'], 'in-fd');
    expect(json['type'], 'cash');
    expect(Item.fromJson(json), fd);

    // An account type this version doesn't know keeps the stored type.
    final future = Item.fromJson({...json, 'kind': 'de-bausparvertrag'});
    expect(future.kind, isNull);
    expect(future.type, AssetClass.cash);

    // copyWith keeps both.
    expect(fd.copyWith(value: 1).kind, fd.kind);
  });

  test('an account type decides the broad type, also after a reload', () {
    final odd = Item(
      name: 'FD',
      currency: 'INR',
      value: 1,
      type: AssetClass.stocks,
      kind: AccountKind.fromId('in-fd'),
    );
    expect(odd.type, AssetClass.cash);
    expect(odd.toJson()['type'], 'cash');
    expect(Item.fromJson(odd.toJson()).type, AssetClass.cash);
    expect(Item.fromJson(odd.toJson()), odd);
  });

  test('cards that hold money are not read as debts', () {
    expect(parseType('Gift card')?.type, AssetClass.otherAsset);
    expect(parseType('Amazon gift vouchers')?.type, AssetClass.otherAsset);
    expect(parseType('Debit card')?.type, AssetClass.cash);
    expect(parseType('Prepaid card')?.type, AssetClass.cash);
    expect(parseType('Credit card')?.type, AssetClass.card);
    expect(parseType('Store card')?.type, AssetClass.card);
  });

  test('loose words give the same answer when read many times', () {
    for (var i = 0; i < 3; i++) {
      expect(parseType('my isa', currency: 'GBP')?.kind?.id, 'uk-ss-isa');
      expect(parseType('roth', currency: 'USD')?.kind?.id, 'us-roth-ira');
      expect(parseType('roth', currency: 'GBP')?.kind, isNull);
    }
  });

  test('account type ids are unique and each is an asset', () {
    final ids = accountKinds.map((k) => k.id).toSet();
    expect(ids.length, accountKinds.length);
    final classIds = AssetClass.values.map((t) => t.id).toSet();
    expect(ids.intersection(classIds), isEmpty);
    for (final k in accountKinds) {
      expect(AccountKind.fromId(k.id), same(k));
      expect(parseType(k.fullLabel)?.kind, same(k));
      expect(parseType(k.label)?.kind, same(k));
    }
    for (final r in Region.values) {
      expect(AccountKind.inRegion(r), isNotEmpty);
    }
  });

  test('regions list the ones for the given currencies first', () {
    expect(Region.ordered(['GBP', 'INR', 'GBP']).take(2), [
      Region.uk,
      Region.india,
    ]);
    expect(Region.ordered(const []).length, Region.values.length);
  });

  test('type ids are unique and every type has a label', () {
    final ids = AssetClass.values.map((t) => t.id).toSet();
    expect(ids.length, AssetClass.values.length);
    for (final t in AssetClass.values) {
      expect(AssetClass.fromId(t.id), t);
      expect(parseAssetClass(t.label), t);
      expect(t.label, isNotEmpty);
    }
    expect(AssetClass.assets.every((t) => !t.owed), isTrue);
    expect(AssetClass.debts.every((t) => t.owed), isTrue);
  });

  test('money added survives a JSON round trip and is left out when unset', () {
    final withAdded = entry(DateTime(2026, 3, 1), const [
      Item(name: 'Cash', currency: 'INR', value: 10),
    ], added: const MoneyAdded(-2500.5, 'INR'));
    final json =
        jsonDecode(jsonEncode(withAdded.toJson())) as Map<String, dynamic>;
    expect(json['added'], {'amount': -2500.5, 'currency': 'INR'});
    final back = Entry.fromJson(json);
    expect(back.added, const MoneyAdded(-2500.5, 'INR'));

    final without = entry(DateTime(2026, 3, 1), const []);
    expect(without.toJson().containsKey('added'), isFalse);
    expect(Entry.fromJson(without.toJson()).added, isNull);
  });

  test('a file from 1.2, without money added, reads as before', () {
    final back = AppData.fromJson({
      'format': 'worthly',
      'version': 1,
      'settings': {'homeCurrency': 'USD'},
      'entries': [
        {
          'id': 'a',
          'date': '2026-01-01',
          'rates': {'base': 'USD'},
          'items': [
            {'name': 'Cash', 'currency': 'USD', 'value': 5, 'type': 'cash'},
          ],
        },
      ],
    });
    expect(back.entries.single.added, isNull);
    expect(back.entries.single.items.single.value, 5);
  });

  test('odd money added is ignored, and the rest of the entry kept', () {
    for (final odd in <Object?>[
      'lots',
      5,
      <String, Object?>{'amount': '5', 'currency': 'USD'},
      <String, Object?>{'amount': 5},
      <String, Object?>{'amount': 5, 'currency': ''},
    ]) {
      final e = Entry.fromJson({
        'id': 'a',
        'date': '2026-01-01',
        'rates': {'base': 'USD'},
        'items': const <Object>[],
        'added': odd,
      });
      expect(e.added, isNull, reason: '$odd');
    }
  });

  test('money added too large to save again is refused', () {
    expect(
      () => AppData.fromJson({
        'version': 1,
        'entries': [
          {
            'id': 'a',
            'date': '2026-01-01',
            'rates': {'base': 'USD'},
            'items': const <Object>[],
            'added': {'amount': double.infinity, 'currency': 'USD'},
          },
        ],
      }),
      throwsFormatException,
    );
  });

  test('copyWith keeps money added unless told otherwise', () {
    final e = entry(
      DateTime(2026, 3, 1),
      const [],
      added: const MoneyAdded(100, 'USD'),
    );
    expect(e.copyWith(rates: usdBase(eur: 1.2)).added, e.added);
    expect(
      e.copyWith(added: const MoneyAdded(5, 'EUR')).added,
      const MoneyAdded(5, 'EUR'),
    );
    expect(e.copyWith(clearAdded: true).added, isNull);
  });

  test('rejects files from a newer version', () {
    expect(
      () => AppData.fromJson({'format': 'worthly', 'version': 99}),
      throwsFormatException,
    );
  });

  test('rates convert both ways through the base', () {
    final r = usdBase();
    expect(r.convert(100, 'EUR', 'INR'), closeTo(100 * 1.08 * 92, 1e-6));
    expect(r.convert(92, 'INR', 'USD'), closeTo(1, 1e-12));
    expect(r.convert(1, 'JPY', 'USD'), isNull);
    expect(r.withValue('JPY', 0.0065).manual, isTrue);
  });

  test('needsBackup follows changes and backups', () {
    final d = AppData(changedAt: DateTime(2026, 1, 2));
    expect(d.needsBackup, isTrue);
    final backed = d.copyWith(
      settings: d.settings.copyWith(lastBackupAt: DateTime(2026, 1, 3)),
    );
    expect(backed.needsBackup, isFalse);
  });
}
