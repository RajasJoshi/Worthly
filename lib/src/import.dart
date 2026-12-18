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
    // Worthly's own CSV export guards formula-like text with an
    // apostrophe; .xlsx cells are read exactly as written.
    rows = [
      for (final r in parseCsv(utf8.decode(bytes, allowMalformed: true)))
        [for (final c in r) unguardCsvCell(c)],
    ];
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
    this.type = -1,
    this.kind = -1,
    this.added = -1,
    this.addedCurrency = -1,
    this.fixedAddedCurrency,
  });

  final int name;
  final int value;
  final int currency;
  final String? fixedCurrency;
  final int date;
  final DateTime? fixedDate;
  final int owed;

  /// The column with each item's type, such as "Stocks" or "Home loan".
  final int type;

  /// The column with each item's account type, such as "Fixed deposit" or
  /// "Cash ISA".
  final int kind;

  /// The column with the money added since the entry before, on any row
  /// of that date.
  final int added;

  /// The column with the currency of [added]. Without it, money added is
  /// in [fixedAddedCurrency], or else in [fixedCurrency].
  final int addedCurrency;
  final String? fixedAddedCurrency;

  ImportMapping copyWith({
    int? name,
    int? value,
    int? currency,
    String? fixedCurrency,
    int? date,
    DateTime? fixedDate,
    int? owed,
    int? type,
    int? kind,
    int? added,
    int? addedCurrency,
    String? fixedAddedCurrency,
  }) => ImportMapping(
    name: name ?? this.name,
    value: value ?? this.value,
    currency: currency ?? this.currency,
    fixedCurrency: fixedCurrency ?? this.fixedCurrency,
    date: date ?? this.date,
    fixedDate: fixedDate ?? this.fixedDate,
    owed: owed ?? this.owed,
    type: type ?? this.type,
    kind: kind ?? this.kind,
    added: added ?? this.added,
    addedCurrency: addedCurrency ?? this.addedCurrency,
    fixedAddedCurrency: fixedAddedCurrency ?? this.fixedAddedCurrency,
  );
}

/// A first guess at the mapping from the headings.
ImportMapping guessMapping(
  List<String> headers, {
  required String homeCurrency,
  required DateTime today,
}) {
  int find(List<String> words, {Set<int> skip = const {}}) {
    for (final w in words) {
      for (var i = 0; i < headers.length; i++) {
        if (!skip.contains(i) && headers[i].toLowerCase().contains(w)) {
          return i;
        }
      }
    }
    return -1;
  }

  // Only clear names, so that a heading such as "Date added" isn't taken
  // for money added.
  final added = find(['money added', 'amount added', 'net contribution']);
  final addedCurrency = added < 0
      ? -1
      : find(['added currency', 'added ccy', 'contribution currency']);
  final moneyAdded = {added, addedCurrency};
  final name = find([
    'item',
    'name',
    'account',
    'asset',
    'description',
  ], skip: moneyAdded);
  final currency = find(['currency', 'ccy', 'cur'], skip: moneyAdded);
  final date = find(['date', 'as of', 'day']);
  final owed = find(['owe', 'debt', 'liabil', 'loan']);
  final kind = find(
    ['account type', 'scheme', 'product', 'wrapper'],
    skip: {name},
  );
  final type = find(['type', 'class', 'category', 'kind'], skip: {name, kind});
  var value = find(['value', 'amount', 'balance', 'total'], skip: moneyAdded);
  if (value == owed) value = -1;
  return ImportMapping(
    name: name,
    value: value,
    currency: currency,
    fixedCurrency: homeCurrency,
    date: date,
    fixedDate: dateOnly(today),
    owed: owed,
    type: type,
    kind: kind,
    added: added,
    addedCurrency: addedCurrency,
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
  const ImportRow(this.date, this.item, {this.added});
  final DateTime date;
  final Item item;

  /// The money added that this row gives for its date, if any.
  final MoneyAdded? added;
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

  /// Dates that get money added.
  Set<DateTime> get datesWithAdded => {
    for (final r in rows)
      if (r.added != null) r.date,
  };
}

/// Checks each row against [m]. A row needs a name, a number and a known
/// currency. A negative value, a yes in the owed column or a debt type
/// (such as "Mortgage") is read as something owed. The account type column
/// is read first, then the type column; a type the app doesn't recognise
/// is read as "Other assets" or "Other debts". Money added is read from
/// any row of a date that has it; one that isn't a number or has an
/// unknown currency is left out, and the row is imported without it. Dates
/// that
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
    ParsedType? read(int col) =>
        col < 0 ? null : parseType(t.cell(row, col), currency: currency);
    final fromKind = read(m.kind);
    final fromType = read(m.type);
    final kind = fromKind?.kind ?? fromType?.kind;
    final named = kind?.type ?? fromKind?.type ?? fromType?.type;
    final fits = named != null && (named.owed || !owed);
    final addedAmount = m.added < 0 ? null : parseAmount(t.cell(row, m.added));
    final addedCurrency =
        (m.addedCurrency < 0
                ? (m.fixedAddedCurrency ?? m.fixedCurrency ?? '')
                : t.cell(row, m.addedCurrency))
            .toUpperCase();
    ok.add(
      ImportRow(
        dateOnly(date),
        Item(
          name: name,
          currency: currency,
          value: value.abs(),
          type: fits ? named : AssetClass.fallback(owed: owed),
          kind: fits ? kind : null,
        ),
        added: addedAmount != null && currencyByCode.containsKey(addedCurrency)
            ? MoneyAdded(addedAmount, addedCurrency)
            : null,
      ),
    );
  }
  return ImportCheck(ok, t.rows.length, skipped);
}

/// Groups rows into one entry per date, with empty rates (to be fetched).
/// An entry's money added is the first a row of its date gives.
List<Entry> entriesFromImport(ImportCheck check, String homeCurrency) {
  final byDate = <DateTime, List<Item>>{};
  final added = <DateTime, MoneyAdded>{};
  for (final r in check.rows) {
    byDate.putIfAbsent(r.date, () => []).add(r.item);
    if (r.added case final a?) added.putIfAbsent(r.date, () => a);
  }
  return [
    for (final d in byDate.keys)
      Entry(
        id: newId(),
        date: d,
        rates: Rates(base: homeCurrency),
        items: byDate[d]!,
        added: added[d],
      ),
  ];
}
