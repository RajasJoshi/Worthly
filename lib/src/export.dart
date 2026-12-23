// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// The table that spreadsheet exports write: one row per item, with its
/// value in the home currency at that entry's rates. CSV and .xlsx export
/// share it, and both import back with the same columns.
library;

import 'model.dart';
import 'savings.dart';

class ExportTable {
  const ExportTable(this.headers, this.rows, {required this.centsColumn});
  final List<String> headers;

  /// The column with each value in the home currency, which is rounded to
  /// cents and shown with two decimals.
  final int centsColumn;

  /// Each cell is a [DateTime] (a date), a [double] (a number), a [String]
  /// or null (empty).
  final List<List<Object?>> rows;
}

/// Once some entry has money added, two more columns follow the others:
/// the money added and its currency, on each entry's first row. Once some
/// item is entered by weight or units, three more come last: the quantity,
/// its unit and the price of one unit, filled for those items only. Files
/// from people who use neither stay as they were.
ExportTable exportTable(AppData data) {
  final home = data.settings.homeCurrency ?? 'USD';
  final withAdded = anyMoneyAdded(data.entries);
  final withHoldings = data.entries.any(
    (e) => e.items.any((i) => i.holding != null),
  );
  return ExportTable(
    [
      'Date',
      'Item',
      'Type',
      'Account type',
      'Currency',
      'Value',
      'I owe this',
      'Value in $home',
      if (withAdded) ...['Money added', 'Money added currency'],
      if (withHoldings) ...['Quantity', 'Unit', 'Price per unit'],
    ],
    [
      for (final e in data.entries)
        for (final (n, i) in e.items.indexed)
          [
            e.date,
            i.name,
            i.type.label,
            i.kind?.fullLabel,
            i.currency,
            i.value,
            i.owed ? 'yes' : 'no',
            switch (e.rates.convert(i.value, i.currency, home)) {
              final v? => double.parse(v.toStringAsFixed(2)),
              null => null,
            },
            if (withAdded) ...[
              if (n == 0) e.added?.amount else null,
              if (n == 0) e.added?.currency else null,
            ],
            if (withHoldings) ...[
              i.holding?.quantity,
              i.holding?.unit.label,
              i.holding?.price,
            ],
          ],
    ],
    centsColumn: 7,
  );
}

/// Writes [v] with every digit Dart keeps for it, never in exponent
/// notation, so that a spreadsheet and Worthly's own import read back the
/// same number. 1e-7 is written as 0.0000001.
String plainNumber(double v) {
  if (!v.isFinite) return '';
  if (v == v.roundToDouble() && v.abs() < 1e21) return v.toStringAsFixed(0);
  final s = v.toString();
  final e = s.indexOf('e');
  if (e < 0) return s;
  final negative = s.startsWith('-');
  final mantissa = s.substring(negative ? 1 : 0, e);
  final exponent = int.parse(s.substring(e + 1));
  final dot = mantissa.indexOf('.');
  final digits = mantissa.replaceAll('.', '');
  final point = (dot < 0 ? mantissa.length : dot) + exponent;
  final String plain;
  if (point <= 0) {
    plain = '0.${'0' * -point}$digits';
  } else if (point >= digits.length) {
    plain = digits + '0' * (point - digits.length);
  } else {
    plain = '${digits.substring(0, point)}.${digits.substring(point)}';
  }
  return negative ? '-$plain' : plain;
}
