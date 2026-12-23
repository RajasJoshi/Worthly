// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:worthly/src/config.dart';
import 'package:worthly/src/updates.dart';

const releaseDownloads = '$releasesUrl/download';

/// GitHub's answer for a release, with only the fields the app reads.
String releaseJson({
  String tag = 'v1.2.0',
  String body = '### Added\n\n- A thing.',
  Map<String, int>? assets,
  String? downloadBase,
  String? page,
}) => jsonEncode({
  'tag_name': tag,
  'html_url': page ?? '$releasesUrl/tag/$tag',
  'body': body,
  'draft': false,
  'prerelease': false,
  'published_at': '2026-12-20T10:00:00Z',
  'assets': [
    for (final e
        in (assets ??
                {
                  'worthly-$tag-android.apk': 5,
                  'worthly-$tag-linux-x64.tar.gz': 3,
                  'SHA256SUMS.txt': 100,
                })
            .entries)
      {
        'name': e.key,
        'size': e.value,
        'browser_download_url':
            '${downloadBase ?? releaseDownloads}/$tag/${e.key}',
      },
  ],
});

String sha256Hex(List<int> bytes) {
  final h = Sha256().toSync().hashSync(bytes).bytes;
  return h.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// A GitHub that serves one release with an APK of [apk].
http.Client fakeGitHub({
  String tag = 'v1.2.0',
  List<int> apk = const [1, 2, 3, 4, 5],
  String? sums,
  int status = 200,
  List<Uri>? log,
}) => MockClient((req) async {
  log?.add(req.url);
  final path = req.url.path;
  if (path.endsWith('/releases/latest')) {
    return http.Response(status == 200 ? releaseJson(tag: tag) : '{}', status);
  }
  if (path.endsWith('SHA256SUMS.txt')) {
    return http.Response(
      sums ?? '${sha256Hex(apk)}  worthly-$tag-android.apk\n',
      200,
    );
  }
  if (path.endsWith('.apk')) return http.Response.bytes(apk, 200);
  return http.Response('', 404);
});

class FakeInstaller implements UpdateInstaller {
  FakeInstaller(this.dir);
  final Directory dir;
  bool allowed = true;
  bool metered = false;

  /// What the app last asked of the background job, null if nothing.
  bool? background;
  final installed = <String>[];
  final opened = <Uri>[];
  final _outcomes = StreamController<InstallOutcome>.broadcast();

  void report(InstallOutcome o) => _outcomes.add(o);

  @override
  Future<bool> canInstall() async => allowed;

  @override
  Future<InstallStart> install(String path) async {
    if (!allowed) return InstallStart.needsPermission;
    installed.add(path);
    return InstallStart.started;
  }

  @override
  Future<bool> meteredNetwork() async => metered;

  @override
  Future<void> setBackgroundDownloads(bool on) async => background = on;

  @override
  Stream<InstallOutcome> get outcomes => _outcomes.stream;

  @override
  Future<void> openPage(Uri page) async => opened.add(page);

  @override
  Future<Directory> downloadDir() async => dir;
}

/// Like [fakeGitHub], but the APK arrives only as the test adds pieces to
/// [apk], so a download can be watched and cancelled half way. [bytes] is
/// the whole APK, for its checksum and size. A second download of the APK
/// comes from [retry].
http.Client slowGitHub(
  StreamController<List<int>> apk, {
  required List<int> bytes,
  StreamController<List<int>>? retry,
  String tag = 'v1.2.0',
  void Function()? onApk,
}) {
  var downloads = 0;
  return MockClient.streaming((req, _) async {
    final path = req.url.path;
    if (path.endsWith('.apk')) {
      onApk?.call();
      final stream = downloads++ == 0 || retry == null
          ? apk.stream
          : retry.stream;
      return http.StreamedResponse(stream, 200);
    }
    final String body;
    if (path.endsWith('/releases/latest')) {
      body = releaseJson(
        tag: tag,
        assets: {
          'worthly-$tag-android.apk': bytes.length,
          'SHA256SUMS.txt': 100,
        },
      );
    } else if (path.endsWith('SHA256SUMS.txt')) {
      body = '${sha256Hex(bytes)}  worthly-$tag-android.apk\n';
    } else {
      return http.StreamedResponse(const Stream.empty(), 404);
    }
    return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
  });
}
