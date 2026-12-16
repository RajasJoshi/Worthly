// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Formatting and parsing of amounts, dates and rates.
library;

import 'currencies.dart';

const minus = '−';
const mask = '••••••';

/// Groups the digits of a whole number: 2,500,000 or, Indian style,
/// 25,00,000.
String groupDigits(String digits, {bool indian = false}) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var head = digits.substring(0, digits.length - 3);
  final size = indian ? 2 : 3;
  final parts = <String>[];
  while (head.length > size) {
    parts.insert(0, head.substring(head.length - size));
    head = head.substring(0, head.length - size);
  }
  if (head.isNotEmpty) parts.insert(0, head);
  return '${parts.join(',')},$last3';
}

/// Formats [amount] in [code], such as `$1,234`, `₹2,50,000` or
/// `CHF 1,200.50`.
///
/// [decimals] defaults to the currency's usual places, but whole amounts
/// drop them unless [fixed] is true. [indian] groups rupee amounts the
/// Indian way. [signed] adds a plus sign to positive amounts.
String formatMoney(
  double amount,
  String code, {
  bool indian = true,
  int? decimals,
  bool fixed = false,
  bool signed = false,
}) {
  final cur = currencyOf(code);
  var places = decimals ?? cur.decimals;
  final negative = amount < 0;
  final abs = amount.abs();
  var text = abs.toStringAsFixed(places);
  if (!fixed && places > 0 && text.endsWith('.${'0' * places}')) {
    places = 0;
    text = abs.toStringAsFixed(0);
  }
  final dot = text.indexOf('.');
  final whole = dot < 0 ? text : text.substring(0, dot);
  final frac = dot < 0 ? '' : text.substring(dot);
  final grouped = groupDigits(whole, indian: indian && code == 'INR') + frac;
  final isZero = double.parse(text) == 0;
  final sign = isZero
      ? ''
      : negative
      ? minus
      : signed
      ? '+'
      : '';
  final body = cur.symbol.isEmpty
      ? '${cur.code} $grouped'
      : '${cur.symbol}$grouped';
  return '$sign$body';
}

/// A signed percentage, such as +8.5%, −3.8% or +1,250%: one decimal
/// under 100%, whole numbers from there. A value that rounds to nothing
/// shows as 0.0%, with no sign. A million percent or more shows as
/// "over +999,999%", and a value that isn't a number as "–".
String formatPercent(double percent) {
  if (percent.isNaN) return '–';
  final abs = percent.abs();
  if (abs >= 999999.5) {
    return 'over ${percent < 0 ? minus : '+'}999,999%';
  }
  final places = abs < 99.95 ? 1 : 0;
  final text = abs.toStringAsFixed(places);
  final dot = text.indexOf('.');
  final whole = dot < 0 ? text : text.substring(0, dot);
  final frac = dot < 0 ? '' : text.substring(dot);
  final sign = double.parse(text) == 0
      ? ''
      : percent < 0
      ? minus
      : '+';
  return '$sign${groupDigits(whole)}$frac%';
}

/// Whole-unit amount, as used for totals.
String formatTotal(
  double amount,
  String code, {
  bool indian = true,
  bool signed = false,
}) => formatMoney(amount, code, indian: indian, decimals: 0, signed: signed);

/// A plain number for an input box: no symbol or grouping.
String formatPlain(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  var s = value.toStringAsFixed(6);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
}

/// Formats a rate such as 1.08 or 92.00, with at least 2 and at most 6
/// significant decimals.
String formatRate(double rate) {
  if (rate >= 1) return rate.toStringAsFixed(rate >= 1000 ? 2 : 2);
  var places = 4;
  while (places < 8 && double.parse(rate.toStringAsFixed(places)) == 0) {
    places++;
  }
  return rate.toStringAsFixed(places);
}

/// Parses an amount typed by the user or read from a spreadsheet, such as
/// `1,234.50`, `₹2,50,000`, `£6000` or `(500)`. Returns null if there is no
/// number in it.
double? parseAmount(String? text) {
  if (text == null) return null;
  var s = text.trim();
  if (s.isEmpty) return null;
  var negative = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }
  s = s.replaceAll(minus, '-');
  if (s.contains('-')) negative = true;
  // Keep digits and separators only.
  s = s.replaceAll(RegExp(r'[^0-9.,]'), '');
  if (s.isEmpty) return null;
  final lastDot = s.lastIndexOf('.');
  final lastComma = s.lastIndexOf(',');
  if (lastComma > lastDot && s.length - lastComma - 1 != 3 && lastDot < 0) {
    // A decimal comma, as in 12,5.
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (lastComma > lastDot && lastDot >= 0) {
    // 1.234,56
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else {
    s = s.replaceAll(',', '');
  }
  final v = double.tryParse(s);
  // A number too long for a double reads as infinity, which cannot be
  // saved as JSON. Treat it as no number.
  if (v == null || !v.isFinite) return null;
  return negative ? -v : v;
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// 1 Dec 2026
String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// 1 Dec
String formatDayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// Dec
String monthName(int month) => _months[month - 1];

/// Parses a date from a spreadsheet cell or a typed field. Understands
/// 2026-12-01, 01/12/2026 (day first unless that is impossible),
/// 1 Dec 2026, Dec 1 2026 and spreadsheet serial numbers.
DateTime? parseDate(String? text) {
  if (text == null) return null;
  final s = text.trim();
  if (s.isEmpty) return null;

  final serial = double.tryParse(s);
  if (serial != null) {
    // Spreadsheet day numbers: 1900 date system, as Excel and LibreOffice
    // write them. Accept roughly the years 1955 to 2119.
    if (serial >= 20000 && serial <= 80000) {
      return DateTime.utc(1899, 12, 30)
          .add(Duration(days: serial.floor()))
          .let((d) => DateTime(d.year, d.month, d.day));
    }
    return null;
  }

  var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
  if (m != null) {
    return _make(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})$').firstMatch(s);
  if (m != null) {
    var a = int.parse(m[1]!), b = int.parse(m[2]!);
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    // Day first, unless the second number cannot be a month.
    if (b > 12 && a <= 12) return _make(y, a, b);
    return _make(y, b, a);
  }
  m = RegExp(r'^(\d{1,2})\s+([A-Za-z]{3,})\.?,?\s+(\d{4})$').firstMatch(s);
  if (m != null) {
    final mon = _monthIndex(m[2]!);
    if (mon != null) return _make(int.parse(m[3]!), mon, int.parse(m[1]!));
  }
  m = RegExp(r'^([A-Za-z]{3,})\.?\s+(\d{1,2}),?\s+(\d{4})$').firstMatch(s);
  if (m != null) {
    final mon = _monthIndex(m[1]!);
    if (mon != null) return _make(int.parse(m[3]!), mon, int.parse(m[2]!));
  }
  return null;
}

int? _monthIndex(String name) {
  final i = _months.indexWhere(
    (m) => name.toLowerCase().startsWith(m.toLowerCase()),
  );
  return i < 0 ? null : i + 1;
}

DateTime? _make(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final date = DateTime(y, m, d);
  if (date.month != m) return null; // 31 Feb and the like
  return date;
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
