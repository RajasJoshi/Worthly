// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// A small reader for the first worksheet of an .xlsx file, which reads
/// cell values only (text, numbers, booleans and cached formula results),
/// and a writer for the export.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'export.dart';
import 'model.dart';

class XlsxException implements Exception {
  const XlsxException(this.message);
  final String message;
  @override
  String toString() => message;
}

List<List<String>> readXlsx(List<int> bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const XlsxException('This is not an .xlsx file.');
  }
  String? text(String name) {
    final f = zip.findFile(name);
    if (f == null) return null;
    // The size comes from the file's own directory, and the archive
    // package never unpacks an entry past it, so checking it first keeps
    // a small, highly compressed file from filling memory.
    if (f.size > maxPartBytes) {
      throw const XlsxException('This spreadsheet is too large to import.');
    }
    return utf8.decode(f.content);
  }

  try {
    final sheetPath = _firstSheetPath(text) ?? 'xl/worksheets/sheet1.xml';
    final sheetXml = text(sheetPath);
    if (sheetXml == null) {
      throw const XlsxException('This spreadsheet has no sheets.');
    }
    final shared = _sharedStrings(text('xl/sharedStrings.xml'));
    return _readSheet(XmlDocument.parse(sheetXml), shared);
  } on XlsxException {
    rethrow;
  } catch (_) {
    throw const XlsxException('This spreadsheet could not be read.');
  }
}

String? _firstSheetPath(String? Function(String) text) {
  final wb = text('xl/workbook.xml');
  final rels = text('xl/_rels/workbook.xml.rels');
  if (wb == null || rels == null) return null;
  final sheet = XmlDocument.parse(wb).findAllElements('sheet').firstOrNull;
  if (sheet == null) return null;
  final rid = sheet.attributes
      .firstWhere(
        (a) => a.name.local == 'id' && a.name.prefix == 'r',
        orElse: () => XmlAttribute(XmlName('id'), ''),
      )
      .value;
  for (final r in XmlDocument.parse(rels).findAllElements('Relationship')) {
    if (r.getAttribute('Id') == rid) {
      var target = r.getAttribute('Target') ?? '';
      if (target.startsWith('/')) return target.substring(1);
      return 'xl/$target';
    }
  }
  return null;
}

List<String> _sharedStrings(String? xml) {
  if (xml == null) return const [];
  return [
    for (final si in XmlDocument.parse(xml).findAllElements('si'))
      si.findAllElements('t').map((t) => t.innerText).join(),
  ];
}

/// The largest part of an .xlsx file that import unpacks, such as the
/// sheet or its shared text. Import reads at most four parts. A sheet this
/// size holds well over 100,000 rows.
const maxPartBytes = 20 * 1024 * 1024;

/// Excel and LibreOffice stop at column XFD, the 16,384th.
const maxColumns = 16384;

int _columnIndex(String ref) {
  var n = 0;
  for (final c in ref.codeUnits) {
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
    // Stop early so a crafted reference cannot overflow.
    if (n > maxColumns) break;
  }
  return n - 1;
}

List<List<String>> _readSheet(XmlDocument doc, List<String> shared) {
  final rows = <List<String>>[];
  for (final row in doc.findAllElements('row')) {
    final cells = <int, String>{};
    var next = 0;
    for (final c in row.findElements('c')) {
      final ref = c.getAttribute('r');
      final col = ref == null ? next : _columnIndex(ref);
      // A cell far to the right would make every row that wide.
      if (col >= maxColumns) {
        throw const XlsxException('This spreadsheet has too many columns.');
      }
      next = col + 1;
      final type = c.getAttribute('t');
      String value;
      if (type == 'inlineStr') {
        value = c.findAllElements('t').map((t) => t.innerText).join();
      } else {
        final v = c.getElement('v')?.innerText ?? '';
        if (type == 's') {
          final i = int.tryParse(v);
          value = i != null && i < shared.length ? shared[i] : '';
        } else if (type == 'b') {
          value = v == '1' ? 'TRUE' : 'FALSE';
        } else {
          value = v;
        }
      }
      cells[col] = value;
    }
    if (cells.isEmpty) continue;
    final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    final list = List<String>.generate(width, (i) => cells[i] ?? '');
    if (list.any((s) => s.trim().isNotEmpty)) rows.add(list);
  }
  return rows;
}

/// The [exportTable] as an .xlsx workbook with one sheet. Dates are real
/// spreadsheet dates and amounts are numbers, so they sort and sum. Text is
/// written as inline strings, which spreadsheets never run as formulas.
Uint8List xlsxBytes(AppData data) {
  final t = exportTable(data);
  final sheet = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="$_mainNs">')
    ..write(
      '<sheetViews><sheetView workbookViewId="0">'
      '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
      '</sheetView></sheetViews>',
    )
    ..write('<cols>');
  const widths = [12, 28, 18, 28, 10, 14, 11, 16, 14, 20];
  for (var i = 0; i < t.headers.length; i++) {
    final w = i < widths.length ? widths[i] : 14;
    sheet.write(
      '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>',
    );
  }
  sheet
    ..write('</cols><sheetData>')
    ..write(_row(1, [for (final h in t.headers) h], header: true, cents: -1));
  for (var r = 0; r < t.rows.length; r++) {
    sheet.write(_row(r + 2, t.rows[r], cents: t.centsColumn));
  }
  sheet.write('</sheetData></worksheet>');

  final a = Archive()
    ..add(ArchiveFile.string('[Content_Types].xml', _contentTypes))
    ..add(ArchiveFile.string('_rels/.rels', _rootRels))
    ..add(ArchiveFile.string('xl/workbook.xml', _workbook))
    ..add(ArchiveFile.string('xl/_rels/workbook.xml.rels', _workbookRels))
    ..add(ArchiveFile.string('xl/styles.xml', _styles))
    ..add(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet.toString()));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

const _mainNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

/// Style indexes in [_styles].
const _dateStyle = 1, _centsStyle = 2, _headerStyle = 3;

String _row(
  int r,
  List<Object?> cells, {
  required int cents,
  bool header = false,
}) {
  final b = StringBuffer('<row r="$r">');
  for (var i = 0; i < cells.length; i++) {
    final ref = '${_columnName(i)}$r';
    switch (cells[i]) {
      case final String s:
        final style = header ? ' s="$_headerStyle"' : '';
        b.write(
          '<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">'
          '${_escape(s)}</t></is></c>',
        );
      case final DateTime d:
        final days = DateTime.utc(
          d.year,
          d.month,
          d.day,
        ).difference(DateTime.utc(1899, 12, 30)).inDays;
        if (days >= 20000 && days <= 80000) {
          b.write('<c r="$ref" s="$_dateStyle"><v>$days</v></c>');
        } else {
          // parseDate reads day numbers only from 1954 to 2119, and Excel
          // shows days before March 1900 one day off, so other dates are
          // written as text such as 1950-06-30.
          b.write(
            '<c r="$ref" t="inlineStr"><is><t>${formatIsoDate(d)}</t></is></c>',
          );
        }
      case final double v:
        final style = i == cents ? ' s="$_centsStyle"' : '';
        b.write('<c r="$ref"$style><v>${plainNumber(v)}</v></c>');
      default:
        break; // an empty cell
    }
  }
  b.write('</row>');
  return b.toString();
}

String _columnName(int index) {
  var n = index + 1;
  var s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

/// Escapes XML and drops characters XML 1.0 can't hold: control
/// characters, U+FFFE, U+FFFF and unpaired surrogates. A carriage return
/// is written as a character reference, because a reader turns a literal
/// one into a line feed.
String _escape(String s) => s
    .replaceAll(_notXml, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll('\r', '&#13;');

final _notXml = RegExp(
  r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'
  r'|[\uD800-\uDBFF](?![\uDC00-\uDFFF])'
  r'|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
);

const _contentTypes =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '</Types>';

const _rootRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>';

const _workbook =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<workbook xmlns="$_mainNs" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
    '<sheets><sheet name="Worthly" sheetId="1" r:id="rId1"/></sheets>'
    '</workbook>';

const _workbookRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '</Relationships>';

/// Cell styles: 0 plain, 1 date (yyyy-mm-dd), 2 two decimals, 3 bold.
const _styles =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="$_mainNs">'
    '<numFmts count="1"><numFmt numFmtId="164" formatCode="yyyy-mm-dd"/></numFmts>'
    '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="4">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="2" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';
