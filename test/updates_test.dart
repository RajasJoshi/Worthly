// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/config.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';
import 'package:worthly/src/updates.dart';

import 'helpers.dart';
import 'update_fakes.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('worthly-update'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Updater updater({
    http.Client? client,
    UpdatePlatform platform = UpdatePlatform.android,
    String current = '1.1.0',
    FakeInstaller? installer,
    DateTime Function()? clock,
  }) => Updater(
    source: ReleaseSource(client: client ?? fakeGitHub()),
    installer: installer ?? FakeInstaller(tmp),
    current: current,
    platform: platform,
    clock: clock,
  );

  group('Version', () {
    test('reads tags and pubspec versions', () {
      expect(Version.tryParse('v1.2.3'), const Version(1, 2, 3));
      expect(Version.tryParse('1.2.3+4'), const Version(1, 2, 3));
      expect(Version.tryParse('1.2.3-beta.1')!.pre, 'beta.1');
      expect(Version.tryParse('1.2'), isNull);
      expect(Version.tryParse('latest'), isNull);
    });

    test('orders by semantic versioning', () {
      Version v(String s) => Version.tryParse(s)!;
      expect(v('1.10.0') > v('1.9.9'), isTrue);
      expect(v('2.0.0') > v('1.99.99'), isTrue);
      expect(v('1.2.0') > v('1.2.0-rc.1'), isTrue);
      expect(v('1.2.0-rc.2') > v('1.2.0-rc.1'), isTrue);
      expect(v('1.2.0-rc.10') > v('1.2.0-rc.9'), isTrue);
      expect(v('1.2.0-rc') > v('1.2.0-beta'), isTrue);
      expect(v('1.2.0-beta.1') > v('1.2.0-beta'), isTrue);
      expect(v('1.1.0') > v('1.1.0'), isFalse);
    });

    test("the app's own version parses", () {
      expect(Version.tryParse(appVersion), isNotNull);
    });
  });

  group('parseRelease', () {
    test('reads the version, notes, page and downloads', () {
      final r = parseRelease(releaseJson());
      expect(r.version, const Version(1, 2, 0));
      expect(r.tag, 'v1.2.0');
      expect(r.page, Uri.parse('$releasesUrl/tag/v1.2.0'));
      expect(r.assetFor(UpdatePlatform.android)!.size, 5);
      expect(r.assetFor(UpdatePlatform.linux), isNotNull);
      expect(r.assetFor(UpdatePlatform.windows), isNull);
      expect(r.checksums!.name, 'SHA256SUMS.txt');
      expect(r.publishedAt!.toUtc(), DateTime.utc(2026, 12, 20, 10));
    });

    test('ignores downloads and pages outside the repository', () {
      final r = parseRelease(
        releaseJson(
          downloadBase: 'https://example.com/releases/download',
          page: 'https://example.com/x',
        ),
      );
      expect(r.assets, isEmpty);
      expect(r.page, Uri.parse(releasesUrl));
      final http = parseRelease(
        releaseJson(
          downloadBase: releaseDownloads.replaceFirst('https', 'http'),
        ),
      );
      expect(http.assets, isEmpty);
      final escaped = parseRelease(
        releaseJson(downloadBase: '$releaseDownloads/../../../other/repo'),
      );
      expect(escaped.assets, isEmpty);
    });

    test('takes the repository name in any case', () {
      // GitHub answers with the name as it is spelled now: the repository
      // was renamed from worthly to Worthly after 1.1.0.
      for (final base in [
        'https://github.com/rajasjoshi/worthly/releases',
        'https://github.com/RajasJoshi/Worthly/releases',
        'https://github.com/RAJASJOSHI/WORTHLY/releases',
      ]) {
        final r = parseRelease(
          releaseJson(downloadBase: '$base/download', page: '$base/tag/v1.2.0'),
        );
        expect(r.assetFor(UpdatePlatform.android), isNotNull, reason: base);
        expect(r.page, Uri.parse('$base/tag/v1.2.0'), reason: base);
      }
      final other = parseRelease(
        releaseJson(
          downloadBase:
              'https://github.com/RajasJoshi/Worthly2/releases/download',
        ),
      );
      expect(other.assets, isEmpty);
    });

    test('refuses answers it cannot read', () {
      expect(() => parseRelease('nope'), throwsA(isA<UpdateException>()));
      expect(
        () => parseRelease(releaseJson(tag: 'nightly')),
        throwsA(isA<UpdateException>()),
      );
    });
  });

  test('parseChecksums reads sha256sum output', () {
    final a = 'A' * 64;
    final b = 'b' * 64;
    expect(parseChecksums('$a  one.apk\n$b *two.zip\nnot a line\n'), {
      'one.apk': 'a' * 64,
      'two.zip': b,
    });
  });

  test('readNotes turns Markdown into lines and stops at ---', () {
    expect(
      readNotes(
        '### Added\n\n- Each change shows a **percentage**, such as\n'
        '  `+8.5%`.\n- See [the docs](https://x.invalid).\n\nA paragraph\n'
        'on two lines.\n\n---\n\nThe macOS app is not notarised.',
      ),
      const [
        NoteLine(NoteKind.heading, 'Added'),
        NoteLine(
          NoteKind.bullet,
          'Each change shows a percentage, such as +8.5%.',
        ),
        NoteLine(NoteKind.bullet, 'See the docs.'),
        NoteLine(NoteKind.paragraph, 'A paragraph on two lines.'),
      ],
    );
  });

  group('ReleaseSource', () {
    test('asks GitHub for the latest release and nothing else', () async {
      final log = <Uri>[];
      final r = await ReleaseSource(client: fakeGitHub(log: log)).latest();
      expect(r.tag, 'v1.2.0');
      expect(log.single, Uri.parse('$releasesApiUrl/releases/latest'));
      expect(log.single.query, isEmpty);
    });

    test('turns failures into an UpdateException', () async {
      for (final status in [403, 404, 429, 500]) {
        await expectLater(
          ReleaseSource(client: fakeGitHub(status: status)).latest(),
          throwsA(isA<UpdateException>()),
        );
      }
      await expectLater(
        ReleaseSource(client: fakeRates(fail: true)).latest(),
        throwsA(isA<UpdateException>()),
      );
    });

    test('download checks the size and checksum', () async {
      final apk = [9, 8, 7, 6, 5];
      final src = ReleaseSource(client: fakeGitHub(apk: apk));
      final r = await src.latest();
      final asset = r.assetFor(UpdatePlatform.android)!;
      final file = File('${tmp.path}/a/update.apk');
      final seen = <double>[];
      await src.download(
        asset,
        file,
        sha256: sha256Hex(apk),
        onProgress: seen.add,
      );
      expect(file.readAsBytesSync(), apk);
      expect(seen.last, 1.0);

      await expectLater(
        src.download(asset, file, sha256: 'f' * 64),
        throwsA(isA<UpdateException>()),
      );
      expect(file.existsSync(), isFalse, reason: 'a bad download is deleted');

      final short = ReleaseSource(client: fakeGitHub(apk: [1, 2]));
      await expectLater(
        short.download(asset, file, sha256: sha256Hex([1, 2])),
        throwsA(isA<UpdateException>()),
      );
      expect(file.existsSync(), isFalse);
    });
  });

  group('Updater', () {
    test('finds a newer release', () async {
      final u = updater();
      await u.check();
      expect(u.status, UpdateStatus.available);
      expect(u.release!.tag, 'v1.2.0');
      expect(u.showNotice, isTrue);
    });

    test('says so when up to date or newer', () async {
      for (final current in ['1.2.0', '1.3.0']) {
        final u = updater(current: current);
        await u.check();
        expect(u.status, UpdateStatus.upToDate);
        expect(u.release, isNull);
      }
    });

    test('a failed check keeps a release it already found', () async {
      var fail = false;
      final client = MockClient((req) async {
        if (fail) throw const SocketException('offline');
        return http.Response(releaseJson(), 200);
      });
      final u = updater(client: client);
      await u.check();
      fail = true;
      await u.check();
      expect(u.status, UpdateStatus.available);
      expect(u.message, isNotNull);

      final fresh = updater(client: client);
      await fresh.check();
      expect(fresh.status, UpdateStatus.checkFailed);
    });

    test('checks again only once a day', () async {
      var now = DateTime(2026, 12, 20, 9);
      final log = <Uri>[];
      final u = updater(
        client: fakeGitHub(log: log),
        clock: () => now,
      );
      await u.checkIfDue();
      now = now.add(const Duration(hours: 23));
      await u.checkIfDue();
      expect(log, hasLength(1));
      now = now.add(const Duration(hours: 2));
      await u.checkIfDue();
      expect(log, hasLength(2));
    });

    test('closing the notice hides it until a newer release', () async {
      var tag = 'v1.2.0';
      final client = MockClient(
        (req) async => http.Response(releaseJson(tag: tag), 200),
      );
      final u = updater(client: client);
      await u.check();
      u.dismiss();
      expect(u.showNotice, isFalse);
      await u.check();
      expect(u.showNotice, isFalse);
      tag = 'v1.3.0';
      await u.check();
      expect(u.showNotice, isTrue);
    });

    test('on Android, downloads, checks and installs', () async {
      final installer = FakeInstaller(tmp);
      final u = updater(installer: installer);
      await u.check();
      await u.update();
      expect(u.status, UpdateStatus.installing);
      expect(
        installer.installed.single,
        endsWith('worthly-v1.2.0-android.apk'),
      );
      expect(File(installer.installed.single).readAsBytesSync(), [
        1,
        2,
        3,
        4,
        5,
      ]);
      expect(installer.opened, isEmpty);
    });

    test('a checksum mismatch stops before the installer', () async {
      final installer = FakeInstaller(tmp);
      final u = updater(
        client: fakeGitHub(sums: '${'0' * 64}  worthly-v1.2.0-android.apk'),
        installer: installer,
      );
      await u.check();
      await u.update();
      expect(u.status, UpdateStatus.failed);
      expect(u.message, contains('checksum'));
      expect(installer.installed, isEmpty);
      expect(tmp.listSync(), isEmpty);
    });

    test('a release without a checksum for the APK is not installed', () async {
      final installer = FakeInstaller(tmp);
      final u = updater(
        client: fakeGitHub(sums: '${'0' * 64}  other.apk'),
        installer: installer,
      );
      await u.check();
      await u.update();
      expect(u.status, UpdateStatus.failed);
      expect(installer.installed, isEmpty);
    });

    test('waits for permission, then installs when allowed', () async {
      final installer = FakeInstaller(tmp)..allowed = false;
      final u = updater(installer: installer);
      await u.check();
      await u.update();
      expect(u.status, UpdateStatus.needsPermission);

      // Came back without allowing it: no loop back to the settings.
      await u.resumed(automatic: false);
      expect(u.status, UpdateStatus.available);
      expect(u.message, contains('not allowed'));

      installer.allowed = true;
      await u.update();
      expect(installer.installed, hasLength(1));
    });

    test(
      'resuming after allowing installs without downloading again',
      () async {
        final log = <Uri>[];
        final installer = FakeInstaller(tmp)..allowed = false;
        final u = updater(
          client: fakeGitHub(log: log),
          installer: installer,
        );
        await u.check();
        await u.update();
        final downloads = log.length;
        installer.allowed = true;
        await u.resumed(automatic: true);
        expect(installer.installed, hasLength(1));
        expect(log, hasLength(downloads));
      },
    );

    test("reports what Android's installer said", () async {
      final installer = FakeInstaller(tmp);
      final u = updater(installer: installer);
      await u.check();
      await u.update();
      installer.report(InstallOutcome.conflict);
      await pumpEventQueue();
      expect(u.status, UpdateStatus.failed);
      expect(u.message, contains('different key'));
      installer.report(InstallOutcome.cancelled);
      await pumpEventQueue();
      expect(u.status, UpdateStatus.available);
    });

    test('on a computer, opens the release page instead', () async {
      final installer = FakeInstaller(tmp);
      final u = updater(platform: UpdatePlatform.linux, installer: installer);
      await u.check();
      await u.update();
      expect(installer.opened.single, Uri.parse('$releasesUrl/tag/v1.2.0'));
      expect(installer.installed, isEmpty);
      expect(u.installsHere, isFalse);
    });

    test('cancelling stops the download and keeps the offer', () async {
      final bytes = List<int>.generate(1000, (i) => i % 256);
      final apk = StreamController<List<int>>();
      final installer = FakeInstaller(tmp);
      final u = updater(
        client: slowGitHub(apk, bytes: bytes),
        installer: installer,
      );
      await u.check();
      final run = u.update();
      apk.add(bytes.sublist(0, 400));
      while (u.progress == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(u.status, UpdateStatus.downloading);
      expect(u.progress, closeTo(0.4, 0.001));
      expect(u.showNotice, isTrue);

      u.cancel();
      expect(u.status, UpdateStatus.available);
      expect(u.progress, 0);
      apk.add(bytes.sublist(400, 600)); // the next piece ends it
      await run;
      expect(u.status, UpdateStatus.available);
      expect(u.message, isNull);
      expect(installer.installed, isEmpty);
      expect(tmp.listSync(), isEmpty, reason: 'the part download is deleted');
      await apk.close();
    });

    test('a new download waits for a cancelled one to wind up', () async {
      final bytes = List<int>.generate(10, (i) => i);
      final first = StreamController<List<int>>();
      final installer = FakeInstaller(tmp);
      var calls = 0;
      final second = StreamController<List<int>>();
      final client = slowGitHub(
        first,
        bytes: bytes,
        retry: second,
        onApk: () => calls++,
      );
      final u = updater(client: client, installer: installer);
      await u.check();
      final one = u.update();
      first.add(bytes.sublist(0, 3));
      while (u.progress == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      u.cancel();
      final two = u.update();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1, reason: 'waits until the first has deleted its file');
      first.add(bytes.sublist(3, 5));
      await one;
      while (calls < 2) {
        await Future<void>.delayed(Duration.zero);
      }
      second.add(bytes);
      await second.close();
      await two;
      expect(installer.installed, hasLength(1));
      expect(File(installer.installed.single).readAsBytesSync(), bytes);
      await first.close();
    });

    test('a hidden notice shows again while downloading', () async {
      final bytes = List<int>.generate(10, (i) => i);
      final apk = StreamController<List<int>>();
      final u = updater(client: slowGitHub(apk, bytes: bytes));
      await u.check();
      u.dismiss();
      expect(u.showNotice, isFalse);
      final run = u.update();
      while (u.status != UpdateStatus.downloading) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(u.showNotice, isTrue);
      u.cancel();
      expect(u.showNotice, isFalse);
      // The download may not have started reading the file yet.
      apk.add(bytes);
      unawaited(apk.close());
      await run;
    });

    test('cleanUp deletes old downloads and keeps a newer release', () async {
      File('${tmp.path}/old.apk').writeAsBytesSync([1]);
      File('${tmp.path}/worthly-v1.1.0-android.apk').writeAsBytesSync([1]);
      File('${tmp.path}/worthly-v1.2.0-android.apk').writeAsBytesSync([1]);
      File('${tmp.path}/worthly-v1.2.0-linux-x64.tar.gz').writeAsBytesSync([1]);
      final stale = File('${tmp.path}/worthly-v1.3.0-android.apk.part')
        ..writeAsBytesSync([1])
        ..setLastModifiedSync(
          DateTime.now().subtract(const Duration(hours: 2)),
        );
      File('${tmp.path}/worthly-v1.4.0-android.apk.part').writeAsBytesSync([1]);
      Directory('${tmp.path}/sub').createSync();
      await updater().cleanUp();
      expect(stale.existsSync(), isFalse);
      expect(tmp.listSync().map((f) => f.uri.pathSegments.last).toSet(), {
        'worthly-v1.2.0-android.apk',
        'worthly-v1.4.0-android.apk.part',
      });
    });
  });

  test('downloading ahead is on unless turned off', () {
    expect(const Settings().downloadUpdates, isTrue);
    expect(
      Settings.fromJson(const <String, dynamic>{}).downloadUpdates,
      isTrue,
      reason: 'older files',
    );
    final off = const Settings(downloadUpdates: false).toJson();
    expect(off['downloadUpdates'], isFalse);
    expect(Settings.fromJson(off).downloadUpdates, isFalse);
  });

  group('asking first', () {
    test('asks once per check on Android, never on a computer', () async {
      final u = updater();
      await u.check();
      expect(u.shouldAsk, isTrue);
      u.markAsked();
      expect(u.shouldAsk, isFalse);
      await u.check();
      expect(u.shouldAsk, isTrue, reason: 'a later check asks again');
      u.dismiss();
      expect(u.shouldAsk, isFalse, reason: 'the notice was closed');

      final desktop = updater(platform: UpdatePlatform.linux);
      await desktop.check();
      expect(desktop.shouldAsk, isFalse);
    });

    test('the overlay shows from yes until the install starts', () async {
      final i = FakeInstaller(tmp);
      final u = updater(installer: i);
      await u.check();
      expect(u.pausing, isFalse);
      final run = u.update();
      expect(u.pausing, isTrue);
      expect(u.shouldAsk, isFalse);
      await run;
      expect(u.status, UpdateStatus.installing);
      expect(u.pausing, isTrue);

      i.report(InstallOutcome.cancelled);
      await pumpEventQueue();
      expect(u.pausing, isFalse);
      expect(u.status, UpdateStatus.available);
    });

    test('a failure stays in the overlay until closed', () async {
      final u = updater(
        client: fakeGitHub(sums: '${'0' * 64}  worthly-v1.2.0-android.apk\n'),
      );
      await u.check();
      await u.update();
      expect(u.status, UpdateStatus.failed);
      expect(u.pausing, isTrue);
      u.closeOverlay();
      expect(u.pausing, isFalse);
      expect(u.status, UpdateStatus.failed);
    });

    test('closing the overlay while waiting for permission', () async {
      final i = FakeInstaller(tmp)..allowed = false;
      final u = updater(installer: i);
      await u.check();
      await u.update();
      expect(u.status, UpdateStatus.needsPermission);
      expect(u.pausing, isTrue);
      u.closeOverlay();
      expect(u.pausing, isFalse);
      expect(u.status, UpdateStatus.available);
      expect(i.installed, isEmpty);
    });

    test('cancelling the download closes the overlay', () async {
      final bytes = List<int>.generate(10, (i) => i);
      final apk = StreamController<List<int>>();
      final u = updater(client: slowGitHub(apk, bytes: bytes));
      await u.check();
      final run = u.update();
      expect(u.pausing, isTrue);
      u.cancel();
      expect(u.pausing, isFalse);
      apk.add(bytes);
      unawaited(apk.close());
      await run;
    });

    test('yes during a download ahead installs when it finishes', () async {
      final bytes = List<int>.generate(10, (i) => i);
      final apk = StreamController<List<int>>();
      final i = FakeInstaller(tmp);
      final u = updater(
        installer: i,
        client: slowGitHub(apk, bytes: bytes),
      );
      await u.setDownloadAhead(true);
      final checking = u.check();
      while (u.status != UpdateStatus.downloading) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(u.pausing, isFalse, reason: 'downloading ahead is quiet');
      expect(u.shouldAsk, isTrue);
      await u.update();
      expect(u.pausing, isTrue);
      apk.add(bytes);
      await apk.close();
      await checking;
      expect(i.installed, hasLength(1));
      expect(u.status, UpdateStatus.installing);
    });
  });

  group('downloading ahead', () {
    const apk = [1, 2, 3, 4, 5];
    File saved() => File('${tmp.path}/worthly-v1.2.0-android.apk');

    test('downloads by itself, then waits for the user', () async {
      final i = FakeInstaller(tmp);
      final u = updater(installer: i);
      await u.setDownloadAhead(true);
      expect(i.background, isTrue, reason: 'the background job is on');
      await u.check();
      expect(u.status, UpdateStatus.ready);
      expect(saved().readAsBytesSync(), apk);
      expect(i.installed, isEmpty, reason: 'never installs while open');

      await u.update();
      expect(i.installed.single, saved().path);
      expect(u.status, UpdateStatus.installing);
    });

    test('wait for a free network to download', () async {
      final log = <Uri>[];
      final i = FakeInstaller(tmp)..metered = true;
      final u = updater(
        installer: i,
        client: fakeGitHub(log: log),
      );
      await u.setDownloadAhead(true);
      await u.check();
      expect(u.status, UpdateStatus.available);
      expect(u.message, isNull);
      expect(log.where((l) => l.path.endsWith('.apk')), isEmpty);
    });

    test('use a download that is already saved, on any network', () async {
      saved().writeAsBytesSync(apk);
      final log = <Uri>[];
      final i = FakeInstaller(tmp)..metered = true;
      final u = updater(
        installer: i,
        client: fakeGitHub(log: log),
      );
      await u.setDownloadAhead(true);
      await u.check();
      expect(u.status, UpdateStatus.ready);
      expect(log.where((l) => l.path.endsWith('.apk')), isEmpty);
    });

    test('download again over a saved file that does not match', () async {
      saved().writeAsBytesSync([9, 9, 9, 9, 9]);
      final u = updater();
      await u.setDownloadAhead(true);
      await u.check();
      expect(u.status, UpdateStatus.ready);
      expect(saved().readAsBytesSync(), apk);
    });

    test('a failed download leaves the update on offer', () async {
      final u = updater(
        client: fakeGitHub(sums: '${'0' * 64}  worthly-v1.2.0-android.apk\n'),
      );
      await u.setDownloadAhead(true);
      await u.check();
      expect(u.status, UpdateStatus.available);
      expect(u.message, contains('checksum'));
      expect(saved().existsSync(), isFalse);
    });

    test('turned off, only the user starts a download', () async {
      final i = FakeInstaller(tmp);
      final u = updater(installer: i);
      await u.setDownloadAhead(false);
      expect(i.background, isFalse);
      await u.check();
      expect(u.status, UpdateStatus.available);
      expect(saved().existsSync(), isFalse);

      await u.setDownloadAhead(true);
      expect(u.status, UpdateStatus.ready, reason: 'turning on downloads');
    });

    test('a manual update uses the saved download', () async {
      saved().writeAsBytesSync(apk);
      final log = <Uri>[];
      final i = FakeInstaller(tmp);
      final u = updater(
        installer: i,
        client: fakeGitHub(log: log),
      );
      await u.check();
      await u.update();
      expect(i.installed.single, saved().path);
      expect(log.where((l) => l.path.endsWith('.apk')), isEmpty);
    });

    test('leave computers alone', () async {
      final i = FakeInstaller(tmp);
      final u = updater(installer: i, platform: UpdatePlatform.linux);
      await u.setDownloadAhead(true);
      await u.check();
      expect(i.background, isNull);
      expect(u.status, UpdateStatus.available);
      expect(tmp.listSync(), isEmpty);
    });
  });

  group('AppState', () {
    AppState stateWith(Updater u) => AppState(
      storage: MemoryStorage(),
      rates: RateSource(client: fakeRates()),
      device: FakeDevice(),
      updates: u,
    );

    test('checks when the app opens, unless turned off', () async {
      final log = <Uri>[];
      // On mobile data, so no download ahead keeps the updater busy.
      final s = stateWith(
        updater(
          client: fakeGitHub(log: log),
          installer: FakeInstaller(tmp)..metered = true,
        ),
      );
      bool check(Uri u) => u.path.endsWith('/releases/latest');
      await s.init();
      await pumpEventQueue();
      expect(log.where(check), hasLength(1));
      expect(s.updates!.release, isNotNull);
      log.clear();

      await s.updateSettings(s.settings.copyWith(checkForUpdates: false));
      expect(s.updates!.release, isNull);
      s.resumed();
      await pumpEventQueue();
      expect(log, isEmpty, reason: 'no check while turned off');

      await s.updateSettings(s.settings.copyWith(checkForUpdates: true));
      await pumpEventQueue();
      expect(log.where(check), hasLength(1), reason: 'turning it on checks');
    });

    test('downloading ahead follows both settings', () async {
      final i = FakeInstaller(tmp);
      final s = stateWith(updater(installer: i));
      await s.init();
      await pumpEventQueue();
      expect(i.background, isTrue, reason: 'on by default');
      expect(s.updates!.downloadAhead, isTrue);

      await s.updateSettings(s.settings.copyWith(downloadUpdates: false));
      expect(i.background, isFalse);

      await s.updateSettings(s.settings.copyWith(downloadUpdates: true));
      expect(i.background, isTrue);

      await s.updateSettings(s.settings.copyWith(checkForUpdates: false));
      expect(i.background, isFalse, reason: 'no checks, no updates');
      expect(s.settings.downloadUpdates, isTrue);
    });

    test('restoring a backup keeps the setting of this device', () async {
      final s = stateWith(updater());
      await s.init();
      await s.updateSettings(
        s.settings.copyWith(checkForUpdates: false, downloadUpdates: false),
      );
      await s.restore(
        s.data.copyWith(
          entries: [],
          settings: s.settings.copyWith(
            checkForUpdates: true,
            downloadUpdates: true,
          ),
        ),
      );
      expect(s.settings.checkForUpdates, isFalse);
      expect(s.settings.downloadUpdates, isFalse);
    });
  });
}
