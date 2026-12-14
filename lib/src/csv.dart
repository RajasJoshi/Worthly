// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// CSV export and parsing (RFC 4180).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'model.dart';
import 'money.dart';

String _cell(String s) {
  if (s.contains(RegExp(r'[",\r\n]')) || s.startsWith(RegExp(r'[=+\-@]'))) {
    // Quote, and guard against spreadsheet formulas in item names.
    final guarded = s.startsWith(RegExp(r'[=+\-@]')) ? "'$s" : s;
    return '"${guarded.replaceAll('"', '""')}"';
  }
  return s;
}

/// One row per item, with its value in the home currency at that entry's
/// rates.
Uint8List csvBytes(AppData data) {
  final home = data.settings.homeCurrency ?? 'USD';
  final b = StringBuffer()
    ..write(
      'Date,Item,Type,Account type,Currency,Value,I owe this,Value in $home\r\n',
    );
  for (final e in data.entries) {
    for (final i in e.items) {
      final inHome = e.rates.convert(i.value, i.currency, home);
      b.write(
        [
          formatIsoDate(e.date),
          _cell(i.name),
          _cell(i.type.label),
          _cell(i.kind?.fullLabel ?? ''),
          i.currency,
          formatPlain(i.value),
          i.owed ? 'yes' : 'no',
          inHome == null ? '' : inHome.toStringAsFixed(2),
        ].join(','),
      );
      b.write('\r\n');
    }
  }
  // A byte order mark helps Excel read the file as UTF-8.
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(b.toString())]);
}

/// Parses CSV text into rows of cells. Accepts commas, semicolons or tabs,
/// whichever the first line uses most.
List<List<String>> parseCsv(String text) {
  if (text.startsWith('﻿')) text = text.substring(1);
  final firstLine = text.split(RegExp(r'\r?\n')).first;
  final sep = [',', ';', '\t'].reduce(
    (a, b) => firstLine.split(a).length >= firstLine.split(b).length ? a : b,
  );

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
