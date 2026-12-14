// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// A small reader for the first worksheet of an .xlsx file. It reads cell
/// values only (text, numbers, booleans and cached formula results).
library;

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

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
    return f == null ? null : utf8.decode(f.content);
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

int _columnIndex(String ref) {
  var n = 0;
  for (final c in ref.codeUnits) {
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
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
