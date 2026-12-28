// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// A small, seeded fuzzing harness for the parsers.
///
/// Dart has no coverage-guided fuzzer like libFuzzer, so this one is
/// generation and mutation based: each target starts from valid inputs
/// (a seed corpus) and from random ones, mutates them, and checks a
/// property on every result, such as "only throws the documented
/// exception" or "reads back what was written".
///
/// Every run is reproducible. Settings come from the environment:
///
/// - `WORTHLY_FUZZ_RUNS`: inputs per target (default 200, quick enough for
///   every `flutter test`).
/// - `WORTHLY_FUZZ_SEED`: the base seed (default fixed, so CI is stable).
///   The weekly Fuzz workflow uses a new seed each time.
/// - `WORTHLY_FUZZ_SECONDS`: optional time limit per target; the target
///   stops early when it runs out.
/// - `WORTHLY_SLOW_SECONDS`: how long one input may take before it counts
///   as too slow (default 2). CI sets it higher, because shared GitHub
///   runners can be slow for reasons that have nothing to do with the code.
///
/// A failing input is written to `build/fuzz-failures/`, and the test
/// message says how to replay it.
///
/// Limits: an input that hangs in synchronous code can only be caught by
/// the test's own timeout. Async work (such as key derivation in an
/// isolate) is reported after [hangLimit], but Dart can't cancel it, so it
/// keeps running in the background. The target fails at that point and
/// runs no more inputs, so the leftover work ends with the test run.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

int _envInt(String name, int fallback) =>
    int.tryParse(Platform.environment[name] ?? '') ?? fallback;

int get fuzzRuns => _envInt('WORTHLY_FUZZ_RUNS', 200);
int get fuzzSeed => _envInt('WORTHLY_FUZZ_SEED', 20261214);
Duration? get fuzzBudget {
  final s = _envInt('WORTHLY_FUZZ_SECONDS', 0);
  return s > 0 ? Duration(seconds: s) : null;
}

/// An input that took longer than this is reported as a failure, because
/// a slow parse of a small file freezes the app. 2 seconds unless
/// `WORTHLY_SLOW_SECONDS` says otherwise.
Duration get slowInput => Duration(seconds: _envInt('WORTHLY_SLOW_SECONDS', 2));

/// Async work on one input is abandoned after this and reported.
const hangLimit = Duration(seconds: 10);

/// Runs [check] on [fuzzRuns] inputs made by [generate]. [encode] turns an
/// input into bytes for the failure file.
void fuzz<T>(
  String name, {
  required T Function(Random random) generate,
  required FutureOr<void> Function(T input) check,
  required List<int> Function(T input) encode,
  Timeout timeout = const Timeout(Duration(minutes: 30)),
}) {
  test('fuzz: $name', timeout: timeout, () async {
    final budget = fuzzBudget;
    final started = DateTime.now();
    for (var i = 0; i < fuzzRuns; i++) {
      if (budget != null && DateTime.now().difference(started) > budget) {
        break;
      }
      final seed = fuzzSeed + i;
      final input = generate(Random(seed));
      final watch = Stopwatch()..start();
      try {
        await Future.sync(() => check(input)).timeout(hangLimit);
      } catch (e, st) {
        final path = _saveFailure(name, seed, encode(input));
        fail(
          'Input $i failed: $e\n'
          'Saved to $path\n'
          'Replay: WORTHLY_FUZZ_SEED=$seed WORTHLY_FUZZ_RUNS=1 '
          'flutter test --tags fuzz --plain-name "fuzz: $name"\n$st',
        );
      }
      if (watch.elapsed > slowInput) {
        final path = _saveFailure(name, seed, encode(input));
        fail(
          'Input $i took ${watch.elapsedMilliseconds} ms.\n'
          'Saved to $path\n'
          'Replay: WORTHLY_FUZZ_SEED=$seed WORTHLY_FUZZ_RUNS=1 '
          'flutter test --tags fuzz --plain-name "fuzz: $name"',
        );
      }
    }
  });
}

String _saveFailure(String name, int seed, List<int> bytes) {
  final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
  final dir = Directory('build/fuzz-failures')..createSync(recursive: true);
  final f = File('${dir.path}/$safe-$seed.bin')..writeAsBytesSync(bytes);
  return f.path;
}

/// Checks that [body] either returns or throws an exception of type [E].
/// Any other error (a TypeError, RangeError, StateError, out of memory) is
/// a bug: the app shows a friendly message only for [E].
Future<R?> onlyThrows<E extends Object, R>(FutureOr<R> Function() body) async {
  try {
    return await body();
  } on E {
    return null;
  }
}

/// Byte-level mutations, in the spirit of libFuzzer's mutators.
class Mutator {
  Mutator(this.random);
  final Random random;

  /// Values that often break parsers.
  static final interesting = <List<int>>[
    for (final s in [
      '0',
      '-1',
      '1e309',
      '-1e309',
      '5e-324',
      'NaN',
      'Infinity',
      '9' * 40,
      '2147483648',
      '9223372036854775808',
      'ZZZZZZ1',
      'XFD1048576',
      '"',
      '""',
      ',',
      ';',
      '\t',
      '\r\n',
      '\n',
      '\u{FEFF}',
      '−',
      '<',
      '>',
      '&amp;',
      ']]>',
      '<![CDATA[',
      'null',
      'true',
      '[]',
      '{}',
      '\\u0000',
      '=1+1',
      '₹',
      '🙂',
    ])
      utf8.encode(s),
  ];

  Uint8List mutate(List<int> input, {int maxSteps = 4}) {
    var out = List<int>.of(input);
    final steps = 1 + random.nextInt(maxSteps);
    for (var s = 0; s < steps; s++) {
      out = _step(out);
    }
    return Uint8List.fromList(out);
  }

  List<int> _step(List<int> b) {
    int pos([int extra = 0]) =>
        b.isEmpty ? 0 : random.nextInt(b.length + extra);
    switch (random.nextInt(8)) {
      case 0: // flip a bit
        if (b.isEmpty) return b;
        final i = pos();
        b[i] ^= 1 << random.nextInt(8);
        return b;
      case 1: // set a random byte
        if (b.isEmpty) return b;
        b[pos()] = random.nextInt(256);
        return b;
      case 2: // delete a range
        if (b.isEmpty) return b;
        final i = pos();
        final n = min(b.length - i, 1 + random.nextInt(16));
        return b..removeRange(i, i + n);
      case 3: // duplicate a range
        if (b.isEmpty) return b;
        final i = pos();
        final n = min(b.length - i, 1 + random.nextInt(32));
        return b..insertAll(pos(1), b.sublist(i, i + n));
      case 4: // insert random bytes
        return b..insertAll(
          pos(1),
          List.generate(1 + random.nextInt(8), (_) => random.nextInt(256)),
        );
      case 5: // insert an interesting value
        return b
          ..insertAll(pos(1), interesting[random.nextInt(interesting.length)]);
      case 6: // replace a run of digits or letters with an interesting value
        if (b.isEmpty) return b;
        final i = pos();
        var j = i;
        while (j < b.length && _isWordByte(b[j])) {
          j++;
        }
        return b
          ..replaceRange(i, j, interesting[random.nextInt(interesting.length)]);
      default: // truncate
        return b.isEmpty ? b : b.sublist(0, pos());
    }
  }

  static bool _isWordByte(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x2E ||
      c == 0x2D;
}

/// Random text drawn mostly from characters that matter to the parsers.
String randomText(Random r, {int maxLength = 40}) {
  const pool = [
    'a', 'Z', ' ', '0', '1', '9', '.', ',', ';', '\t', '"', '\r', '\n', //
    '-', '−', '(', ')', '/', r'$', '€', '₹', '£', '=', '+', '@', "'", //
    'é', '🙂', '\u{FEFF}', '\u0000', 'Dec', 'Jan', '2026', '12', '31',
  ];
  final n = r.nextInt(maxLength + 1);
  return [for (var i = 0; i < n; i++) pool[r.nextInt(pool.length)]].join();
}

/// A random finite double across many magnitudes, signs and fractions.
double randomAmount(Random r) {
  final scale = pow(10, r.nextInt(16) - 4).toDouble();
  final v = (r.nextDouble() * scale * 100).roundToDouble() / 100;
  return r.nextBool() ? v : -v;
}
