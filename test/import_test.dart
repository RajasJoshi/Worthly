// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:worthly/src/csv.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/xlsx.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// Builds a small .xlsx file the way spreadsheet apps do.
List<int> makeXlsx() {
  String sheetRow(int r, List<String> cells) =>
      '<row r="$r">${cells.join()}</row>';
  final shared = [
    'Date',
    'Item',
    'Currency',
    'Value',
    'Owed',
    'Cash',
    'Car loan',
  ];
  const ns =
      'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"';
  final sheet =
      '<?xml version="1.0"?><worksheet $ns><sheetData>'
      '${sheetRow(1, ['<c r="A1" t="s"><v>0</v></c>', '<c r="B1" t="s"><v>1</v></c>', '<c r="C1" t="s"><v>2</v></c>', '<c r="D1" t="s"><v>3</v></c>', '<c r="E1" t="s"><v>4</v></c>'])}'
      '${sheetRow(2, ['<c r="A2"><v>46357</v></c>', '<c r="B2" t="s"><v>5</v></c>', '<c r="C2" t="inlineStr"><is><t>USD</t></is></c>', '<c r="D2"><v>1500.5</v></c>'])}'
      '${sheetRow(3, ['<c r="A3"><v>46357</v></c>', '<c r="B3" t="s"><v>6</v></c>', '<c r="C3" t="inlineStr"><is><t>EUR</t></is></c>', '<c r="D3"><v>8000</v></c>', '<c r="E3" t="b"><v>1</v></c>'])}'
      '</sheetData></worksheet>';
  final sst =
      '<?xml version="1.0"?><sst $ns>${shared.map((s) => '<si><t>$s</t></si>').join()}</sst>';
  const wb =
      '<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>';
  const rels =
      '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="worksheet" Target="worksheets/data.xml"/></Relationships>';
  final a = Archive()
    ..add(ArchiveFile.string('xl/workbook.xml', wb))
    ..add(ArchiveFile.string('xl/_rels/workbook.xml.rels', rels))
    ..add(ArchiveFile.string('xl/sharedStrings.xml', sst))
    ..add(ArchiveFile.string('xl/worksheets/data.xml', sheet));
  return ZipEncoder().encode(a);
}

void main() {
  test('reads the first sheet of an xlsx file', () {
    final rows = readXlsx(makeXlsx());
    expect(rows.first, ['Date', 'Item', 'Currency', 'Value', 'Owed']);
    expect(rows[1], ['46357', 'Cash', 'USD', '1500.5']);
    expect(rows[2][4], 'TRUE');
  });

  test('xlsx: guessed columns import both rows into one entry', () {
    final t = readTable('net.xlsx', makeXlsx());
    final m = guessMapping(
      t.headers,
      homeCurrency: 'USD',
      today: DateTime(2026, 12, 14),
    );
    expect(m.name, 1);
    expect(m.value, 3);
    expect(m.currency, 2);
    expect(m.date, 0);
    expect(m.owed, 4);
    final check = checkImport(t, m);
    expect(check.rows.length, 2);
    expect(check.rows.last.item.owed, isTrue);
    final entries = entriesFromImport(check, 'USD');
    expect(entries.single.date, DateTime(2026, 12, 1));
    expect(entries.single.items.length, 2);
  });

  test('csv: one currency and one date for all rows, bad rows left out', () {
    const text =
        'Account;Balance\nBank;"1.200,50"\nCredit card;-300\n;5\nBroken;abc\n';
    final t = readTable('x.csv', utf8.encode(text));
    expect(t.headers, ['Account', 'Balance']);
    final m = ImportMapping(
      name: 0,
      value: 1,
      fixedCurrency: 'GBP',
      fixedDate: DateTime(2026, 5, 1),
    );
    final check = checkImport(t, m);
    expect(check.total, 4);
    expect(check.rows.length, 2);
    expect(check.rows[0].item.value, 1200.5);
    expect(check.rows[1].item.owed, isTrue);
    expect(check.rows[1].item.value, 300);
  });

  test('dates that already have an entry are skipped', () {
    final t = ImportTable(
      ['Name', 'Value', 'Date'],
      [
        ['A', '1', '2026-01-01'],
        ['B', '2', '2026-02-01'],
      ],
    );
    const m = ImportMapping(name: 0, value: 1, date: 2, fixedCurrency: 'USD');
    final check = checkImport(t, m, existing: {DateTime(2026, 1, 1)});
    expect(check.rows.single.item.name, 'B');
    expect(check.skippedExisting, 1);
  });

  test('csv export quotes names and guards formulas', () {
    final data = AppData(
      settings: const Settings(homeCurrency: 'USD'),
      entries: [
        entry(DateTime(2026, 1, 1), const [
          Item(name: 'Cash, wallet', currency: 'EUR', value: 10),
          Item(name: '=HYPERLINK("x")', currency: 'USD', value: 1, owed: true),
        ]),
      ],
    );
    final text = utf8.decode(csvBytes(data).sublist(3));
    final rows = parseCsv(text);
    expect(rows.first, [
      'Date',
      'Item',
      'Currency',
      'Value',
      'I owe this',
      'Value in USD',
    ]);
    expect(rows[1], ['2026-01-01', 'Cash, wallet', 'EUR', '10', 'no', '10.80']);
    expect(rows[2][1], "'=HYPERLINK(\"x\")");
  });
}
