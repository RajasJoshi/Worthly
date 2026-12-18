// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:worthly/src/csv.dart';
import 'package:worthly/src/export.dart';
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
      'Type',
      'Account type',
      'Currency',
      'Value',
      'I owe this',
      'Value in USD',
    ]);
    expect(rows[1], [
      '2026-01-01',
      'Cash, wallet',
      'Other assets',
      '',
      'EUR',
      '10',
      'no',
      '10.80',
    ]);
    expect(rows[2][1], "'=HYPERLINK(\"x\")");
    expect(unguardCsvCell(rows[2][1]), '=HYPERLINK("x")');
    expect(unguardCsvCell("''=x"), "'=x");
    expect(unguardCsvCell("'Tis"), "'Tis");
    expect(rows[2][2], 'Other debts');
  });

  test('csv export and import keep each item\'s type', () {
    final data = AppData(
      settings: const Settings(homeCurrency: 'USD'),
      entries: [
        entry(DateTime(2026, 1, 1), [
          Item(
            name: 'Index fund',
            currency: 'USD',
            value: 100,
            type: AssetClass.stocks,
          ),
          Item(
            name: 'Home loan',
            currency: 'USD',
            value: 50,
            type: AssetClass.mortgage,
          ),
          Item(name: 'Misc', currency: 'USD', value: 5),
          Item.ofKind(
            name: 'SBI FD',
            currency: 'INR',
            value: 100000,
            kind: AccountKind.fromId('in-fd')!,
          ),
          Item.ofKind(
            name: 'Vanguard',
            currency: 'GBP',
            value: 20000,
            kind: AccountKind.fromId('uk-ss-isa')!,
          ),
        ]),
      ],
    );
    final t = readTable('export.csv', csvBytes(data));
    expect(t.rows[3][3], 'Fixed deposit (India)');
    final m = guessMapping(
      t.headers,
      homeCurrency: 'USD',
      today: DateTime(2026, 12, 14),
    );
    expect(m.name, 1);
    expect(m.type, 2);
    expect(m.kind, 3);
    expect(m.currency, 4);
    expect(m.value, 5);
    final items = checkImport(t, m).rows.map((r) => r.item).toList();
    expect(items, data.entries.single.items);
  });

  AppData exportSample() => AppData(
    settings: const Settings(homeCurrency: 'USD'),
    entries: [
      entry(DateTime(2026, 1, 1), [
        const Item(name: 'Cash, wallet', currency: 'EUR', value: 10.25),
        const Item(
          name: '=HYPERLINK("x") & <b>',
          currency: 'USD',
          value: 1,
          type: AssetClass.card,
        ),
        Item.ofKind(
          name: 'SBI FD',
          currency: 'INR',
          value: 250000,
          kind: AccountKind.fromId('in-fd')!,
        ),
      ]),
      entry(DateTime(2026, 12, 1), [
        Item.ofKind(
          name: 'Vanguard ISA',
          currency: 'GBP',
          value: 1234.5678,
          kind: AccountKind.fromId('uk-ss-isa')!,
        ),
      ], rates: const Rates(base: 'USD')),
      // Amounts with more digits than six decimals or a plain double
      // shows.
      entry(DateTime(2026, 12, 2), const [
        Item(name: 'Dust', currency: 'USD', value: 1.2345678912e-8),
        Item(name: 'Odd cents', currency: 'EUR', value: 0.123456789),
        Item(name: 'Huge', currency: 'JPY', value: 1.5e21),
        // An apostrophe that is part of the name stays.
        Item(name: "'=not a guard", currency: 'USD', value: 3),
        Item(name: "'Tis", currency: 'USD', value: 4),
      ]),
      // Dates Excel can't show right, or Worthly doesn't read as day
      // numbers.
      entry(DateTime(1950, 6, 30), const [
        Item(name: 'Old', currency: 'USD', value: 1),
      ]),
      entry(DateTime(1899, 5, 1), const [
        Item(name: 'Older', currency: 'USD', value: 2),
      ]),
    ],
  );

  for (final (name, bytes) in [
    ('export.csv', csvBytes),
    ('export.xlsx', xlsxBytes),
  ]) {
    test('$name imports back with the same items and dates', () {
      final data = exportSample();
      final t = readTable(name, bytes(data));
      expect(t.rows.length, 11);
      final m = guessMapping(
        t.headers,
        homeCurrency: 'USD',
        today: DateTime(2026, 12, 14),
      );
      expect(
        [m.date, m.name, m.type, m.kind, m.currency, m.value, m.owed],
        [0, 1, 2, 3, 4, 5, 6],
      );
      final rows = checkImport(t, m).rows;
      expect(
        [for (final r in rows) r.date],
        [
          for (final e in data.entries)
            for (final _ in e.items) e.date,
        ],
      );
      expect(
        [for (final r in rows) r.item],
        [for (final e in data.entries) ...e.items],
      );
    });
  }

  test('xlsx export has real dates, numbers and plain text', () {
    final rows = readXlsx(xlsxBytes(exportSample()));
    expect(rows.first, [
      'Date',
      'Item',
      'Type',
      'Account type',
      'Currency',
      'Value',
      'I owe this',
      'Value in USD',
    ]);
    List<String> row(String name) => rows.firstWhere((r) => r[1] == name);
    // A date serial, not text.
    expect(row('Cash, wallet')[0], '46023');
    expect(row('Cash, wallet')[5], '10.25');
    expect(row('Cash, wallet')[7], '11.07');
    // Names are kept as written: inline strings are never formulas.
    expect(row('=HYPERLINK("x") & <b>')[2], 'Credit cards');
    expect(row('SBI FD')[3], 'Fixed deposit (India)');
    // No rate: the value in USD is left empty.
    expect(row('Vanguard ISA').length, 7);
    // Every digit, and never exponent notation.
    expect(row('Dust')[5], '0.000000012345678912');
    expect(row('Odd cents')[5], '0.123456789');
    expect(row('Huge')[5], '1500000000000000000000');
    // Dates outside the day numbers Worthly reads are written as text.
    expect(row('Old')[0], '1950-06-30');
    expect(row('Older')[0], '1899-05-01');
  });

  test('xlsx export drops characters XML cannot hold', () {
    final data = AppData(
      settings: const Settings(homeCurrency: 'USD'),
      entries: [
        entry(DateTime(2026, 1, 1), const [
          Item(
            name: 'a\u0001b\uFFFEc\uFFFFd\uD800e\uDC00f😀',
            currency: 'USD',
            value: 1,
          ),
        ]),
      ],
    );
    final rows = readXlsx(xlsxBytes(data));
    expect(rows[1][1], 'abcdef😀');
  });

  test('plainNumber never uses exponent notation', () {
    expect(plainNumber(0), '0');
    expect(plainNumber(12), '12');
    expect(plainNumber(-0.5), '-0.5');
    expect(plainNumber(1e-7), '0.0000001');
    expect(plainNumber(-2.5e-9), '-0.0000000025');
    expect(plainNumber(1.5e21), '1500000000000000000000');
    expect(plainNumber(1.25e22), '12500000000000000000000');
    for (final v in [1e-7, 1.2345678912e-8, 0.1 + 0.2, 123456.789012345]) {
      expect(double.parse(plainNumber(v)), v);
    }
  });

  test('import reads types from common words', () {
    final t = ImportTable(
      ['Name', 'Value', 'Category'],
      [
        ['HDFC', '10', 'Fixed deposit'],
        ['PPF', '10', 'PPF'],
        ['Zerodha', '10', 'Mutual funds'],
        ['SGB', '10', 'Gold'],
        ['Flat', '10', 'Real estate'],
        ['Car', '10', 'Car loan'],
        ['House', '10', 'Home loan'],
        ['Amex', '10', 'Credit card'],
        ['BTC', '10', 'bitcoin'],
        ['Thing', '10', 'Collectibles'],
        ['Thing 2', '-10', 'Collectibles'],
        ['Owed fund', '-10', 'Stocks'],
        ['Blank', '10', ''],
      ],
    );
    final m = guessMapping(
      t.headers,
      homeCurrency: 'USD',
      today: DateTime(2026, 12, 14),
    );
    expect(m.type, 2);
    final types = [for (final r in checkImport(t, m).rows) r.item.type];
    expect(types, [
      AssetClass.cash,
      AssetClass.retirement,
      AssetClass.stocks,
      AssetClass.metals,
      AssetClass.property,
      AssetClass.loan,
      AssetClass.mortgage,
      AssetClass.card,
      AssetClass.crypto,
      AssetClass.otherAsset,
      AssetClass.otherDebt,
      // A negative value is owed, so an asset type can't hold.
      AssetClass.otherDebt,
      AssetClass.otherAsset,
    ]);
  });

  test('import reads account types, by the currency\'s country', () {
    final t = ImportTable(
      ['Name', 'Currency', 'Value', 'Category'],
      [
        ['SBI', 'INR', '10', 'FD'],
        ['Zerodha Coin', 'INR', '10', 'Mutual fund'],
        ['Vanguard', 'USD', '10', 'Mutual fund'],
        ['ISA', 'GBP', '10', 'Cash ISA'],
        ['ISA 2', 'GBP', '10', 'S&S ISA'],
        ['Fidelity', 'USD', '10', 'Roth IRA'],
        ['Work', 'USD', '10', '401(k)'],
        ['EPF', 'USD', '10', 'EPF (India)'],
        ['EPF 2', 'INR', '10', 'Provident fund'],
      ],
    );
    final m = guessMapping(
      t.headers,
      homeCurrency: 'INR',
      today: DateTime(2026, 12, 14),
    );
    final items = [for (final r in checkImport(t, m).rows) r.item];
    expect(
      [for (final i in items) i.kind?.id],
      [
        'in-fd',
        'in-mf',
        null,
        'uk-cash-isa',
        'uk-ss-isa',
        'us-roth-ira',
        'us-401k',
        'in-epf',
        null,
      ],
    );
    expect(items[2].type, AssetClass.stocks);
    expect(items.last.type, AssetClass.retirement);
  });

  test('a debt type makes a row owed without an owed column', () {
    final t = ImportTable(
      ['Name', 'Value', 'Type'],
      [
        ['Mortgage', '1000', 'Mortgage'],
      ],
    );
    final m = guessMapping(
      t.headers,
      homeCurrency: 'USD',
      today: DateTime(2026, 12, 14),
    );
    final item = checkImport(t, m).rows.single.item;
    expect(item.owed, isTrue);
    expect(item.value, 1000);
  });

  test('without a type column, imported items get Other', () {
    final t = readTable('net.xlsx', makeXlsx());
    final m = guessMapping(
      t.headers,
      homeCurrency: 'USD',
      today: DateTime(2026, 12, 14),
    );
    expect(m.type, -1);
    final types = [for (final r in checkImport(t, m).rows) r.item.type];
    expect(types, [AssetClass.otherAsset, AssetClass.otherDebt]);
  });

  group('money added', () {
    AppData sample() => AppData(
      settings: const Settings(homeCurrency: 'USD'),
      entries: [
        entry(DateTime(2026, 1, 1), const [
          Item(name: 'Cash', currency: 'USD', value: 100),
        ]),
        entry(DateTime(2026, 2, 1), const [
          Item(name: 'Cash', currency: 'USD', value: 300),
          Item(name: 'Card', currency: 'USD', value: 50, owed: true),
        ], added: const MoneyAdded(150.125, 'USD')),
        entry(DateTime(2026, 3, 1), const [
          Item(name: 'Cash', currency: 'EUR', value: 200),
        ], added: const MoneyAdded(-2000, 'INR')),
      ],
    );

    test('exports leave the columns out until some entry has it', () {
      final data = exportSample();
      expect(exportTable(data).headers.length, 8);
      final csv = utf8.decode(csvBytes(data)).split('\r\n').first;
      expect(csv, endsWith('I owe this,Value in USD'));
    });

    test('exports put it on each entry\'s first row', () {
      final t = exportTable(sample());
      expect(t.headers.sublist(7), [
        'Value in USD',
        'Money added',
        'Money added currency',
      ]);
      expect(
        [for (final r in t.rows) r.sublist(8)],
        [
          [null, null],
          [150.125, 'USD'],
          [null, null],
          [-2000.0, 'INR'],
        ],
      );
      // The value in USD still has two decimals; money added keeps every
      // digit.
      final lines = utf8.decode(csvBytes(sample())).split('\r\n');
      expect(lines[2], endsWith(',300,no,300.00,150.125,USD'));
      expect(lines[3], endsWith(',50,yes,50.00,,'));
      expect(lines[4], contains(',200,no,'));
      expect(lines[4], endsWith(',-2000,INR'));
    });

    for (final (name, bytes) in [
      ('export.csv', csvBytes),
      ('export.xlsx', xlsxBytes),
    ]) {
      test('$name imports back with its money added', () {
        final data = sample();
        final t = readTable(name, bytes(data));
        final m = guessMapping(
          t.headers,
          homeCurrency: 'USD',
          today: DateTime(2026, 12, 14),
        );
        expect(
          [m.date, m.name, m.currency, m.value, m.added, m.addedCurrency],
          [0, 1, 4, 5, 8, 9],
        );
        final check = checkImport(t, m);
        expect(
          [for (final r in check.rows) r.item],
          [for (final e in data.entries) ...e.items],
        );
        expect(check.datesWithAdded, {
          DateTime(2026, 2, 1),
          DateTime(2026, 3, 1),
        });
        final entries = entriesFromImport(check, 'USD');
        expect(
          [for (final e in entries) e.added],
          [
            null,
            const MoneyAdded(150.125, 'USD'),
            const MoneyAdded(-2000, 'INR'),
          ],
        );
      });
    }

    test('xlsx export writes money added as numbers', () {
      final rows = readXlsx(xlsxBytes(sample()));
      expect(rows[2].sublist(8), ['150.125', 'USD']);
      expect(rows[4].sublist(8), ['-2000', 'INR']);
    });

    test('a heading like "Date added" is not money added', () {
      final m = guessMapping(
        ['Date added', 'Name', 'Amount'],
        homeCurrency: 'USD',
        today: DateTime(2026, 12, 14),
      );
      expect(m.added, -1);
      expect(m.date, 0);
    });

    test('any row of a date can give it, in the currency chosen', () {
      final t = ImportTable(
        ['Date', 'Item', 'Value', 'Saved'],
        [
          ['2026-01-01', 'Cash', '100', ''],
          ['2026-01-01', 'Fund', '900', '(250)'],
          ['2026-01-01', 'Gold', '10', '999'],
          ['2026-02-01', 'Cash', '200', 'lots'],
        ],
      );
      final m = guessMapping(
        t.headers,
        homeCurrency: 'GBP',
        today: DateTime(2026, 12, 14),
      ).copyWith(added: 3, fixedAddedCurrency: 'EUR');
      final entries = entriesFromImport(checkImport(t, m), 'GBP');
      // The first row that gives it counts; a value that isn't a number
      // is left out, and its row still imports.
      expect(
        [for (final e in entries) e.added],
        [const MoneyAdded(-250, 'EUR'), null],
      );
      expect(entries[1].items.single.name, 'Cash');
      // Without a currency of its own it follows the values' currency.
      final plain = guessMapping(
        t.headers,
        homeCurrency: 'GBP',
        today: DateTime(2026, 12, 14),
      ).copyWith(added: 3);
      expect(
        entriesFromImport(checkImport(t, plain), 'GBP').first.added,
        const MoneyAdded(-250, 'GBP'),
      );
    });

    test('an unknown currency for money added leaves it out', () {
      final t = ImportTable(
        ['Date', 'Item', 'Value', 'Money added', 'Added currency'],
        [
          ['2026-01-01', 'Cash', '100', '50', 'XYZ'],
        ],
      );
      final m = guessMapping(
        t.headers,
        homeCurrency: 'USD',
        today: DateTime(2026, 12, 14),
      );
      expect([m.added, m.addedCurrency], [3, 4]);
      final rows = checkImport(t, m).rows;
      expect(rows.single.item.name, 'Cash');
      expect(rows.single.added, isNull);
    });
  });
}
