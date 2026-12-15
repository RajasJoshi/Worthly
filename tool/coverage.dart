// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Summarises `coverage/lcov.info` (from `flutter test --coverage`).
///
///     dart run tool/coverage.dart [--min 70] [lcov.info]
///
/// Prints line coverage per file and in total, adds the table to the
/// GitHub job summary when run in Actions, and exits with 1 when the total
/// is below `--min`.
library;

import 'dart:io';

void main(List<String> args) {
  var min = 0.0;
  var path = 'coverage/lcov.info';
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--min' && i + 1 < args.length) {
      min = double.parse(args[++i]);
    } else {
      path = args[i];
    }
  }
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('No $path. Run: flutter test --coverage');
    exit(2);
  }

  final found = <String, int>{};
  final hit = <String, int>{};
  String? current;
  for (final line in file.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      current = line.substring(3).replaceAll(r'\', '/');
      final lib = current.indexOf('lib/');
      if (lib > 0) current = current.substring(lib);
    } else if (line.startsWith('LF:') && current != null) {
      found[current] = (found[current] ?? 0) + int.parse(line.substring(3));
    } else if (line.startsWith('LH:') && current != null) {
      hit[current] = (hit[current] ?? 0) + int.parse(line.substring(3));
    }
  }

  String pct(int h, int f) =>
      f == 0 ? '100.0' : (100 * h / f).toStringAsFixed(1);
  final files = found.keys.toList()..sort();
  final totalFound = found.values.fold(0, (a, b) => a + b);
  final totalHit = hit.values.fold(0, (a, b) => a + b);
  final total = totalFound == 0 ? 100.0 : 100 * totalHit / totalFound;

  final table = StringBuffer()
    ..writeln('| File | Lines | Covered |')
    ..writeln('| --- | ---: | ---: |');
  for (final f in files) {
    table.writeln('| `$f` | ${found[f]} | ${pct(hit[f] ?? 0, found[f]!)}% |');
  }
  table.writeln(
    '| **Total** | **$totalFound** | **${total.toStringAsFixed(1)}%** |',
  );
  stdout.write(table);

  final summary = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (summary != null && summary.isNotEmpty) {
    File(
      summary,
    ).writeAsStringSync('## Test coverage\n\n$table\n', mode: FileMode.append);
  }
  if (total < min) {
    stderr.writeln(
      'Line coverage ${total.toStringAsFixed(1)}% is below the minimum '
      '${min.toStringAsFixed(1)}%.',
    );
    exit(1);
  }
}
