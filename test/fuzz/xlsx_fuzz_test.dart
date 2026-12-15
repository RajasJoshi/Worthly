// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/import.dart';
import 'package:worthly/src/xlsx.dart';

import 'fuzz.dart';

const _ns = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"';

/// The parts of a small workbook, as a spreadsheet app writes them.
Map<String, String> seedParts() => {
  'xl/workbook.xml':
      '<?xml version="1.0"?><workbook $_ns '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>',
  'xl/_rels/workbook.xml.rels':
      '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
  'xl/sharedStrings.xml':
      '<?xml version="1.0"?><sst $_ns><si><t>Date</t></si><si><t>Item</t></si>'
      '<si><t>Value</t></si><si><r><t>Car</t></r><r><t> loan</t></r></si></sst>',
  'xl/worksheets/sheet1.xml':
      '<?xml version="1.0"?><worksheet $_ns><sheetData>'
      '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>'
      '<row r="2"><c r="A2"><v>46357</v></c><c r="B2" t="inlineStr"><is><t>Cash</t></is></c><c r="C2"><v>1500.5</v></c></row>'
      '<row r="3"><c r="A3"><v>46357</v></c><c r="B3" t="s"><v>3</v></c><c r="C3"><v>-8000</v></c><c r="D3" t="b"><v>1</v></c></row>'
      '</sheetData></worksheet>',
};

List<int> zipParts(Map<String, String> parts) {
  final a = Archive();
  parts.forEach((name, text) => a.add(ArchiveFile.string(name, text)));
  return ZipEncoder().encode(a);
}

/// Mutates the XML inside the workbook, then zips it again, so the
/// mutations reach the XML reader instead of failing the zip checksum.
List<int> mutatedWorkbook(Random r) {
  final parts = seedParts();
  final names = parts.keys.toList();
  final m = Mutator(r);
  for (var i = 0; i < 1 + r.nextInt(3); i++) {
    final name = names[r.nextInt(names.length)];
    parts[name] = utf8.decode(
      m.mutate(utf8.encode(parts[name]!), maxSteps: 6),
      allowMalformed: true,
    );
  }
  if (r.nextInt(8) == 0) parts.remove(names[r.nextInt(names.length)]);
  return zipParts(parts);
}

void readAndCheck(List<int> bytes) {
  final table = readTable('fuzz.xlsx', bytes);
  final m = guessMapping(
    table.headers,
    homeCurrency: 'USD',
    today: DateTime(2026, 12, 14),
  );
  checkImport(table, m);
}

void main() {
  test('the seed workbook reads', () {
    expect(readXlsx(zipParts(seedParts())), [
      ['Date', 'Item', 'Value'],
      ['46357', 'Cash', '1500.5'],
      ['46357', 'Car loan', '-8000', 'TRUE'],
    ]);
  });

  fuzz<String>(
    'xlsx: any cell reference is read quickly or refused',
    generate: (r) {
      const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
      final col = [
        for (var i = 0; i < 1 + r.nextInt(12); i++)
          // Mostly X, Y and Z, to reach the largest columns.
          letters[r.nextBool() ? r.nextInt(26) : 23 + r.nextInt(3)],
      ].join();
      return '$col${1 + r.nextInt(1048576)}';
    },
    encode: utf8.encode,
    check: (ref) => onlyThrows<XlsxException, void>(() {
      final parts = seedParts();
      parts['xl/worksheets/sheet1.xml'] = parts['xl/worksheets/sheet1.xml']!
          .replaceFirst('r="C2"', 'r="$ref"');
      final rows = readXlsx(zipParts(parts));
      if (rows.any((row) => row.length > maxColumns)) {
        throw StateError('A row is ${rows[1].length} cells wide');
      }
    }),
  );

  fuzz<List<int>>(
    'xlsx: mutated XML only fails with XlsxException',
    generate: mutatedWorkbook,
    encode: (b) => b,
    check: (b) => onlyThrows<XlsxException, void>(() => readAndCheck(b)),
  );

  fuzz<List<int>>(
    'xlsx: mutated zip bytes only fail with XlsxException',
    generate: (r) => Mutator(r).mutate(zipParts(seedParts()), maxSteps: 3),
    encode: (b) => b,
    check: (b) => onlyThrows<XlsxException, void>(() => readAndCheck(b)),
  );
}
