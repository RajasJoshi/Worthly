// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/calc.dart';
import 'package:worthly/src/currencies.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/money.dart';

import 'fuzz.dart';

String _amountText(Random r) => switch (r.nextInt(4)) {
  0 => '9' * (1 + r.nextInt(400)),
  1 => '${r.nextBool() ? '-' : ''}${randomAmount(r)}',
  _ => randomText(r),
};

void main() {
  fuzz<String>(
    'parseAmount gives a finite number or null',
    generate: _amountText,
    encode: utf8.encode,
    check: (s) {
      final v = parseAmount(s);
      if (v != null && !v.isFinite) {
        throw StateError('parseAmount(${jsonEncode(s)}) gave $v');
      }
    },
  );

  fuzz<String>(
    'parseDate never throws',
    generate: randomText,
    encode: utf8.encode,
    check: parseDate,
  );

  fuzz<(double, String, bool)>(
    'formatMoney reads back with parseAmount',
    generate: (r) {
      final codes = [for (final c in currencies) c.code, 'XYZ'];
      return (randomAmount(r), codes[r.nextInt(codes.length)], r.nextBool());
    },
    encode: (t) => utf8.encode('${t.$1} ${t.$2} ${t.$3}'),
    check: (t) {
      final (v, code, indian) = t;
      final places = currencyOf(code).decimals;
      final text = formatMoney(v, code, indian: indian, fixed: true);
      final back = parseAmount(text);
      final want = double.parse(v.toStringAsFixed(places));
      if (back == null || (back - want).abs() > 1e-9 * max(1, want.abs())) {
        throw StateError('$v $code -> "$text" -> $back, want $want');
      }
    },
  );

  fuzz<double>(
    'formatPlain reads back with parseAmount',
    generate: randomAmount,
    encode: (v) => utf8.encode('$v'),
    check: (v) {
      final back = parseAmount(formatPlain(v));
      final want = double.parse(v.toStringAsFixed(6));
      if (back == null || (back - want).abs() > 1e-9 * max(1, want.abs())) {
        throw StateError('$v -> "${formatPlain(v)}" -> $back');
      }
    },
  );

  fuzz<DateTime>(
    'dates read back in both formats',
    generate: (r) =>
        DateTime(1000 + r.nextInt(9000), 1 + r.nextInt(12), 1 + r.nextInt(31)),
    encode: (d) => utf8.encode(d.toIso8601String()),
    check: (d) {
      for (final text in [formatIsoDate(d), formatDate(d)]) {
        if (parseDate(text) != d) {
          throw StateError('"$text" read back as ${parseDate(text)}, want $d');
        }
      }
    },
  );

  fuzz<(double, double)>(
    'formatPercent of any growth is short and well formed',
    generate: (r) =>
        (randomAmount(r) * (r.nextBool() ? 1 : -1), randomAmount(r)),
    encode: (t) => utf8.encode('${t.$1} ${t.$2}'),
    check: (t) {
      final p = growthPercent(t.$1, t.$2);
      if (p == null) return;
      final text = formatPercent(p);
      final ok = RegExp(
        r'^(over [+−]999,999%|0\.0%|[+−](\d{1,3}(,\d{3})*|\d{1,2}\.\d)%)$',
      ).hasMatch(text);
      if (!ok) throw StateError('${t.$1} / ${t.$2} -> $p -> "$text"');
    },
  );
}
