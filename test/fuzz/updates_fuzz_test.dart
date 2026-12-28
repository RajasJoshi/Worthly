// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

@Tags(['fuzz'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/src/config.dart';
import 'package:worthly/src/updates.dart';

import 'fuzz.dart';

void main() {
  const tag = 'v1.2.0';
  final answer = utf8.encode(
    jsonEncode({
      'tag_name': tag,
      'html_url': '$releasesUrl/tag/$tag',
      'body':
          '### Added\n\n- A **new** thing, see [docs](https://x.invalid).\n'
          '  More text.\n\n---\n\nThe macOS app is not notarised.',
      'published_at': '2026-12-20T10:00:00Z',
      'assets': [
        for (final name in [
          'worthly-$tag-android.apk',
          'worthly-$tag-linux-x64.tar.gz',
          'SHA256SUMS.txt',
        ])
          {
            'name': name,
            'size': 1000,
            'browser_download_url': '$releasesUrl/download/$tag/$name',
          },
      ],
    }),
  );

  fuzz<List<int>>(
    'updates: any GitHub answer gives a safe release or an UpdateException',
    generate: (r) => Mutator(r).mutate(answer, maxSteps: 4),
    encode: (b) => b,
    check: (b) async {
      final text = utf8.decode(b, allowMalformed: true);
      final release = await onlyThrows<UpdateException, Release>(
        () => parseRelease(text),
      );
      if (release != null) {
        // Downloads and the page only ever point into the repository.
        // GitHub treats the repository's name in any case as the same
        // repository, and parseRelease accepts that, so compare ignoring case.
        bool inside(Uri u, String prefix) =>
            u.isScheme('https') &&
            '$u'.toLowerCase().startsWith(prefix.toLowerCase());
        for (final a in release.assets) {
          if (!inside(a.url, '$releasesUrl/download/')) {
            throw StateError('Download outside the repository: ${a.url}');
          }
        }
        if (!inside(release.page, releasesUrl)) {
          throw StateError('Page outside the repository: ${release.page}');
        }
        readNotes(release.notes);
      }
      readNotes(text);
      parseChecksums(text);
    },
  );
}
