// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Importing entries from a spreadsheet (.xlsx or CSV): the user matches
/// the file's columns to the app's fields, then rows are grouped by date
/// into entries.
library;

import 'dart:convert';

import 'csv.dart';
import 'currencies.dart';
import 'model.dart';
import 'money.dart';
import 'xlsx.dart';

class ImportTable {
  ImportTable(this.headers, this.rows);
  final List<String> headers;
  final List<List<String>> rows;

  String cell(List<String> row, int col) =>
      col >= 0 && col < row.length ? row[col].trim() : '';
}

/// Reads a spreadsheet file. The first row is taken as the headings.
ImportTable readTable(String fileName, List<int> bytes) {
  final lower = fileName.toLowerCase();
  final List<List<String>> rows;
  if (lower.endsWith('.xlsx')) {
    rows = readXlsx(bytes);
  } else {
    rows = parseCsv(utf8.decode(bytes, allowMalformed: true));
  }
  if (rows.isEmpty) return ImportTable(const [], const []);
  final width = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
  final headers = [
    for (var i = 0; i < width; i++)
      i < rows.first.length && rows.first[i].trim().isNotEmpty
          ? rows.first[i].trim()
          : 'Column ${i + 1}',
  ];
  return ImportTable(headers, rows.sublist(1));
}

/// Which column holds what. A column of -1 means "not in the file", and
/// the fixed value is used instead.
class ImportMapping {
  const ImportMapping({
    this.name = -1,
    this.value = -1,
    this.currency = -1,
    this.fixedCurrency,
    this.date = -1,
    this.fixedDate,
    this.owed = -1,
  });

  final int name;
  final int value;
  final int currency;
  final String? fixedCurrency;
  final int date;
  final DateTime? fixedDate;
  final int owed;

  ImportMapping copyWith({
    int? name,
    int? value,
    int? currency,
    String? fixedCurrency,
    int? date,
    DateTime? fixedDate,
    int? owed,
  }) => ImportMapping(
    name: name ?? this.name,
    value: value ?? this.value,
    currency: currency ?? this.currency,
    fixedCurrency: fixedCurrency ?? this.fixedCurrency,
    date: date ?? this.date,
    fixedDate: fixedDate ?? this.fixedDate,
    owed: owed ?? this.owed,
  );
}

/// A first guess at the mapping from the headings.
ImportMapping guessMapping(
  List<String> headers, {
  required String homeCurrency,
  required DateTime today,
}) {
  int find(List<String> words) {
    for (final w in words) {
      final i = headers.indexWhere((h) => h.toLowerCase().contains(w));
      if (i >= 0) return i;
    }
    return -1;
  }

  final name = find(['item', 'name', 'account', 'asset', 'description']);
  final currency = find(['currency', 'ccy', 'cur']);
  final date = find(['date', 'as of', 'day']);
  final owed = find(['owe', 'debt', 'liabil', 'loan']);
  var value = find(['value', 'amount', 'balance', 'total']);
  if (value == owed) value = -1;
  return ImportMapping(
    name: name,
    value: value,
    currency: currency,
    fixedCurrency: homeCurrency,
    date: date,
    fixedDate: dateOnly(today),
    owed: owed,
  );
}

bool _truthy(String s) => const {
  'yes',
  'y',
  'true',
  '1',
  'x',
  'owed',
  'owe',
  'debt',
  'liability',
  'loan',
}.contains(s.trim().toLowerCase());

class ImportRow {
  const ImportRow(this.date, this.item);
  final DateTime date;
  final Item item;
}

class ImportCheck {
  ImportCheck(this.rows, this.total, this.skippedExisting);

  /// Rows that can be imported.
  final List<ImportRow> rows;

  /// All data rows in the file.
  final int total;

  /// Rows left out because their date already has an entry.
  final int skippedExisting;

  Set<DateTime> get dates => {for (final r in rows) r.date};
}

/// Checks each row against [m]. A row needs a name, a number and a known
/// currency. A negative value is read as something owed. Dates that
/// already have an entry in [existing] are left out, so an import never
/// changes an entry.
ImportCheck checkImport(
  ImportTable t,
  ImportMapping m, {
  Set<DateTime> existing = const {},
}) {
  final ok = <ImportRow>[];
  var skipped = 0;
  for (final row in t.rows) {
    final name = m.name < 0 ? '' : t.cell(row, m.name);
    final value = m.value < 0 ? null : parseAmount(t.cell(row, m.value));
    final currency =
        (m.currency < 0 ? (m.fixedCurrency ?? '') : t.cell(row, m.currency))
            .toUpperCase();
    final date = m.date < 0 ? m.fixedDate : parseDate(t.cell(row, m.date));
    if (name.isEmpty ||
        value == null ||
        date == null ||
        !currencyByCode.containsKey(currency)) {
      continue;
    }
    if (existing.contains(dateOnly(date))) {
      skipped++;
      continue;
    }
    final owed = value < 0 || (m.owed >= 0 && _truthy(t.cell(row, m.owed)));
    ok.add(
      ImportRow(
        dateOnly(date),
        Item(name: name, currency: currency, value: value.abs(), owed: owed),
      ),
    );
  }
  return ImportCheck(ok, t.rows.length, skipped);
}

/// Groups rows into one entry per date, with empty rates (to be fetched).
List<Entry> entriesFromImport(ImportCheck check, String homeCurrency) {
  final byDate = <DateTime, List<Item>>{};
  for (final r in check.rows) {
    byDate.putIfAbsent(r.date, () => []).add(r.item);
  }
  return [
    for (final d in byDate.keys)
      Entry(
        id: newId(),
        date: d,
        rates: Rates(base: homeCurrency),
        items: byDate[d]!,
      ),
  ];
}
