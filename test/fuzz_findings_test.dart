// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Plain tests for the bugs the fuzz tests found, so each stays fixed
/// even when the fuzz tests run with few inputs.
library;

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/backup.dart';
import 'package:worthly/src/csv.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/xlsx.dart';

void main() {
  test('a number too long for a double is not a number', () {
    expect(parseAmount('9' * 400), isNull);
    expect(parseAmount('9' * 300), isNotNull);
  });

  test(
    'separators and line breaks inside quotes do not decide the separator',
    () {
      expect(parseCsv('"a;b;c",d\r\n1,2'), [
        ['a;b;c', 'd'],
        ['1', '2'],
      ]);
      expect(parseCsv('"Value\nin USD"\tItem\r\n5\tCash'), [
        ['Value\nin USD', 'Item'],
        ['5', 'Cash'],
      ]);
      expect(parseCsv('a;b,c;d'), [
        ['a', 'b,c', 'd'],
      ]);
    },
  );

  test('a cell past column XFD is refused instead of filling memory', () {
    const ns =
        'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"';
    final zip = ZipEncoder().encode(
      Archive()..add(
        ArchiveFile.string(
          'xl/worksheets/sheet1.xml',
          '<worksheet $ns><sheetData><row r="1">'
              '<c r="A1" t="inlineStr"><is><t>x</t></is></c>'
              '<c r="ZZZZZZ1"><v>1</v></c></row></sheetData></worksheet>',
        ),
      ),
    );
    expect(() => readXlsx(zip), throwsA(isA<XlsxException>()));
  });

  test('a backup asking for absurd key-derivation work is refused', () async {
    final locked = await encodeEncrypted(AppData(), 'pw', iterations: 10);
    for (final n in [0, -5, maxIterations + 1, 1 << 40]) {
      final w = jsonDecode(utf8.decode(locked)) as Map<String, dynamic>
        ..['iterations'] = n;
      await expectLater(
        decodeBackup(utf8.encode(jsonEncode(w)), password: 'pw'),
        throwsA(isA<BackupException>()),
        reason: '$n',
      );
    }
  });

  test('a backup is never written with a count restore would refuse', () async {
    for (final n in [0, -1, maxIterations + 1]) {
      await expectLater(
        encodeEncrypted(AppData(), 'pw', iterations: n),
        throwsRangeError,
        reason: '$n',
      );
    }
  });

  test('data holding an infinite number is refused when read', () {
    final json =
        '{"format":"worthly","version":1,"entries":[{"id":"a",'
        '"date":"2026-01-01","rates":{"base":"USD"},'
        '"items":[{"name":"x","currency":"USD","value":1e309}]}]}';
    expect(
      () => AppData.fromJson(jsonDecode(json) as Map<String, dynamic>),
      throwsFormatException,
    );
  });

  test('rates out of range are left out', () {
    final r = parseFrankfurter(
      '{"date":"2026-12-11","rates":{"EUR":5e-324,"INR":1e309,"GBP":0.8}}',
      'USD',
    );
    expect(r.values.keys, unorderedEquals(['USD', 'GBP']));
  });

  test('Excel export keeps a carriage return in a name', () {
    final data = AppData(
      settings: const Settings(homeCurrency: 'USD'),
      entries: [
        Entry(
          id: 'a',
          date: DateTime(2026, 1, 1),
          rates: Rates(base: 'USD', values: const {}),
          items: const [Item(name: 'a\rb\r\nc', currency: 'USD', value: 1)],
        ),
      ],
    );
    expect(readXlsx(xlsxBytes(data))[1][1], 'a\rb\r\nc');
  });
}
