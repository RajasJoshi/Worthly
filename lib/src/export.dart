// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// The table that spreadsheet exports write: one row per item, with its
/// value in the home currency at that entry's rates. CSV and .xlsx export
/// share it, and both import back with the same columns.
library;

import 'model.dart';

class ExportTable {
  const ExportTable(this.headers, this.rows);
  final List<String> headers;

  /// Each cell is a [DateTime] (a date), a [double] (a number), a [String]
  /// or null (empty).
  final List<List<Object?>> rows;
}

ExportTable exportTable(AppData data) {
  final home = data.settings.homeCurrency ?? 'USD';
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
    ],
    [
      for (final e in data.entries)
        for (final i in e.items)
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
          ],
    ],
  );
}
