// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// CSV export and parsing (RFC 4180).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'export.dart';
import 'model.dart';

String _cell(String s) {
  final guard = _formulaLike.hasMatch(s);
  if (guard || s.contains(RegExp(r'[",\r\n]'))) {
    // Quote, and guard against spreadsheet formulas in item names.
    final guarded = guard ? "'$s" : s;
    return '"${guarded.replaceAll('"', '""')}"';
  }
  return s;
}

/// Text that starts like a formula, after any apostrophes. A name that
/// already starts with an apostrophe and then =, +, - or @ gets one more,
/// so [unguardCsvCell] gives back exactly what was written.
final _formulaLike = RegExp(r"^'*[=+\-@]");

/// Takes off the apostrophe that CSV export puts before formula-like text.
String unguardCsvCell(String s) =>
    s.startsWith("'") && _formulaLike.hasMatch(s) ? s.substring(1) : s;

/// The [exportTable] as CSV.
Uint8List csvBytes(AppData data) {
  final t = exportTable(data);
  final b = StringBuffer()..write('${t.headers.map(_cell).join(',')}\r\n');
  for (final row in t.rows) {
    final last = row.length - 1;
    b.write(
      [
        for (var i = 0; i < row.length; i++)
          switch (row[i]) {
            final DateTime d => formatIsoDate(d),
            // The value in the home currency, in cents.
            final double v when i == last => v.toStringAsFixed(2),
            final double v => plainNumber(v),
            final String s => _cell(s),
            _ => '',
          },
      ].join(','),
    );
    b.write('\r\n');
  }
  // A byte order mark helps Excel read the file as UTF-8.
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(b.toString())]);
}

/// Parses CSV text into rows of cells. Accepts commas, semicolons or tabs,
/// whichever the first row uses most.
List<List<String>> parseCsv(String text) {
  if (text.startsWith('\ufeff')) text = text.substring(1);
  final sep = _guessSeparator(text);

  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return [
    for (final r in rows)
      if (r.any((c) => c.trim().isNotEmpty)) r,
  ];
}

/// The separator the first row uses most. Separators and line breaks
/// inside quoted cells don't count. A tie goes to the comma, then the
/// semicolon.
String _guessSeparator(String text) {
  final counts = {',': 0, ';': 0, '\t': 0};
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '"') {
      quoted = !quoted;
    } else if (!quoted && (c == '\n' || c == '\r')) {
      break;
    } else if (!quoted && counts.containsKey(c)) {
      counts[c] = counts[c]! + 1;
    }
  }
  return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
}
