// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Checks GitHub for a newer release of Worthly, shows what changed and,
/// on Android, downloads the new APK, checks it and hands it to Android's
/// installer. On Windows, macOS and Linux it opens the release page.
///
/// The check asks GitHub's API for the latest published release. The
/// request carries nothing about the user or their data: GitHub sees the
/// IP address it comes from, as any web server would.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

/// False in builds for app stores, which update the app themselves and
/// don't allow it to update itself. Build with
/// `--dart-define=WORTHLY_UPDATES=false` to leave the updater out.
const updatesBuiltIn = bool.fromEnvironment(
  'WORTHLY_UPDATES',
  defaultValue: true,
);

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The user stopped the download.
class DownloadCancelled extends UpdateException {
  const DownloadCancelled() : super('The download was cancelled.');
}

/// A version such as 1.2.0 or 1.2.0-beta.1, as in pubspec.yaml or a tag
/// such as v1.2.0. Build numbers after `+` are ignored.
class Version implements Comparable<Version> {
  const Version(this.major, this.minor, this.patch, [this.pre = '']);

  final int major;
  final int minor;
  final int patch;

  /// The part after `-`, empty for a normal release.
  final String pre;

  static final _pattern = RegExp(
    r'^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
  );

  /// Null when [text] is not a version.
  static Version? tryParse(String text) {
    final m = _pattern.firstMatch(text.trim());
    if (m == null) return null;
    return Version(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
      m[4] ?? '',
    );
  }

  /// Follows semantic versioning: 1.2.0-beta.1 comes before 1.2.0, and
  /// numeric parts of a pre-release compare as numbers.
  @override
  int compareTo(Version other) {
    for (final d in [
      major - other.major,
      minor - other.minor,
      patch - other.patch,
    ]) {
      if (d != 0) return d.sign;
    }
    if (pre == other.pre) return 0;
    if (pre.isEmpty) return 1;
    if (other.pre.isEmpty) return -1;
    final a = pre.split('.');
    final b = other.pre.split('.');
    for (var i = 0; i < a.length && i < b.length; i++) {
      final x = int.tryParse(a[i]);
      final y = int.tryParse(b[i]);
      final int d;
      if (x != null && y != null) {
        d = x.compareTo(y);
      } else if (x != null) {
        d = -1;
      } else if (y != null) {
        d = 1;
      } else {
        d = a[i].compareTo(b[i]);
      }
      if (d != 0) return d.sign;
    }
    return (a.length - b.length).sign;
  }

  bool operator >(Version other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is Version && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, pre);

  @override
  String toString() =>
      pre.isEmpty ? '$major.$minor.$patch' : '$major.$minor.$patch-$pre';
}

/// The platforms a release has a download for.
enum UpdatePlatform {
  android('-android.apk'),
  linux('-linux-x64.tar.gz'),
  windows('-windows-x64.zip'),
  macos('-macos.zip');

  const UpdatePlatform(this.suffix);

  /// How the release workflow ends this platform's file name.
  final String suffix;

  /// The platform the app runs on, or null where there is no download.
  static UpdatePlatform? get current {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return android;
    if (Platform.isLinux) return linux;
    if (Platform.isWindows) return windows;
    if (Platform.isMacOS) return macos;
    return null;
  }
}

/// One file attached to a release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.url,
    required this.size,
  });
  final String name;
  final Uri url;

  /// In bytes, as GitHub reports it.
  final int size;
}

/// A published release, as GitHub describes it.
class Release {
  const Release({
    required this.version,
    required this.tag,
    required this.page,
    this.notes = '',
    this.publishedAt,
    this.assets = const [],
  });

  final Version version;
  final String tag;

  /// The release's page on GitHub.
  final Uri page;

  /// The release notes, in Markdown.
  final String notes;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;

  /// The download for [platform], if the release has one.
  ReleaseAsset? assetFor(UpdatePlatform platform) {
    for (final a in assets) {
      if (a.name == 'worthly-$tag${platform.suffix}') return a;
    }
    return null;
  }

  /// The file listing every download's SHA-256.
  ReleaseAsset? get checksums {
    for (final a in assets) {
      if (a.name == 'SHA256SUMS.txt') return a;
    }
    return null;
  }
}

/// Reads GitHub's answer for one release. Downloads and pages are only
/// taken from this app's own repository, so a changed answer can't send
/// the app anywhere else.
Release parseRelease(String body) {
  try {
    final j = jsonDecode(body) as Map<String, dynamic>;
    final tag = j['tag_name'] as String;
    final version = Version.tryParse(tag);
    if (version == null) {
      throw UpdateException('The latest release, $tag, has no version.');
    }
    final page = Uri.tryParse(j['html_url'] as String? ?? '');
    final assets = <ReleaseAsset>[];
    for (final a in (j['assets'] as List<dynamic>? ?? const [])) {
      final m = a as Map<String, dynamic>;
      final url = Uri.tryParse(m['browser_download_url'] as String? ?? '');
      if (url == null || !_isOurDownload(url)) continue;
      assets.add(
        ReleaseAsset(
          name: m['name'] as String,
          url: url,
          size: (m['size'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    final published = j['published_at'] as String?;
    return Release(
      version: version,
      tag: tag,
      page: page != null && _isOurPage(page) ? page : Uri.parse(releasesUrl),
      notes: j['body'] as String? ?? '',
      publishedAt: published == null
          ? null
          : DateTime.tryParse(published)?.toLocal(),
      assets: assets,
    );
  } on UpdateException {
    rethrow;
  } catch (_) {
    throw const UpdateException('GitHub sent something unexpected.');
  }
}

bool _isOurPage(Uri u) => _under(u, '$releasesUrl/');

bool _isOurDownload(Uri u) => _under(u, '$releasesUrl/download/');

/// Whether [u] is an https address under [prefix]. GitHub's names ignore
/// case, and its answers use the repository's name as it is spelled now,
/// so github.com/RajasJoshi/Worthly and github.com/rajasjoshi/worthly are
/// the same place.
bool _under(Uri u, String prefix) =>
    u.isScheme('https') && '$u'.toLowerCase().startsWith(prefix.toLowerCase());

/// Reads a SHA256SUMS.txt file (`<hash>  <name>` per line, as `sha256sum`
/// writes it) into a map from file name to lower-case hash.
Map<String, String> parseChecksums(String text) {
  final out = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    final m = RegExp(r'^([0-9a-fA-F]{64}) [ *]?(.+)$').firstMatch(line.trim());
    if (m != null) out[m[2]!.trim()] = m[1]!.toLowerCase();
  }
  return out;
}

/// Turns release notes in Markdown into plain lines for the update dialog:
/// headings, list items and paragraphs. Stops at a `---` line, after which
/// the release workflow adds notes for people downloading by hand.
List<NoteLine> readNotes(String markdown) {
  final out = <NoteLine>[];
  NoteLine? open;
  void flush() {
    if (open != null) out.add(open!);
    open = null;
  }

  for (final raw in const LineSplitter().convert(markdown)) {
    final line = raw.trimRight();
    final t = line.trim();
    if (t == '---' || t == '***') break;
    if (t.isEmpty) {
      flush();
      continue;
    }
    final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(t);
    final bullet = RegExp(r'^[-*+]\s+(.*)$').firstMatch(t);
    if (heading != null) {
      flush();
      out.add(NoteLine(NoteKind.heading, _plain(heading[1]!)));
    } else if (bullet != null) {
      flush();
      open = NoteLine(NoteKind.bullet, _plain(bullet[1]!));
    } else if (open != null) {
      open = NoteLine(open!.kind, '${open!.text} ${_plain(t)}');
    } else {
      open = NoteLine(NoteKind.paragraph, _plain(t));
    }
  }
  flush();
  return out;
}

/// Drops Markdown's inline marks: links keep their words, code and bold
/// keep their text.
String _plain(String s) => s
    .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'\*\*|__|`'), '')
    .trim();

enum NoteKind { heading, bullet, paragraph }

class NoteLine {
  const NoteLine(this.kind, this.text);
  final NoteKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is NoteLine && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => '${kind.name}: $text';
}

/// Talks to GitHub.
class ReleaseSource {
  ReleaseSource({http.Client? client, this.apiUrl = releasesApiUrl})
    : _client = client ?? http.Client();

  final http.Client _client;

  /// The repository's address in GitHub's API.
  final String apiUrl;

  /// Downloads larger than this are refused.
  static const maxDownload = 300 * 1024 * 1024;

  static const _headers = {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  /// The newest published release. Drafts and pre-releases are left out.
  Future<Release> latest() async {
    final http.Response res;
    try {
      res = await _client
          .get(Uri.parse('$apiUrl/releases/latest'), headers: _headers)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const UpdateException(
        'Could not reach GitHub. Check your connection.',
      );
    }
    switch (res.statusCode) {
      case 200:
        return parseRelease(res.body);
      case 404:
        throw const UpdateException('No release has been published yet.');
      case 403 || 429:
        throw const UpdateException(
          'GitHub is limiting checks from your network. Try again later.',
        );
      default:
        throw UpdateException(
          'Could not check for updates (error ${res.statusCode}).',
        );
    }
  }

  /// A small text file from a release, such as SHA256SUMS.txt.
  Future<String> fetchText(ReleaseAsset asset) async {
    if (asset.size > 1024 * 1024) {
      throw UpdateException('${asset.name} is too large.');
    }
    final http.Response res;
    try {
      res = await _client.get(asset.url).timeout(const Duration(seconds: 30));
    } catch (_) {
      throw UpdateException('Could not download ${asset.name}.');
    }
    if (res.statusCode != 200) {
      throw UpdateException(
        'Could not download ${asset.name} (error ${res.statusCode}).',
      );
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  /// Downloads [asset] to [to] and checks that it has the size GitHub
  /// reported and the SHA-256 [sha256]. On any failure, [to] is deleted.
  /// When [cancelled] returns true, the download stops with
  /// [DownloadCancelled] at the next piece that arrives.
  Future<void> download(
    ReleaseAsset asset,
    File to, {
    required String sha256,
    void Function(double progress)? onProgress,
    bool Function()? cancelled,
  }) async {
    if (asset.size <= 0 || asset.size > maxDownload) {
      throw UpdateException('${asset.name} has an unexpected size.');
    }
    final hash = Sha256().toSync().newHashSink();
    await to.parent.create(recursive: true);
    final out = to.openWrite();
    var received = 0;
    var ok = false;
    try {
      final http.StreamedResponse res;
      try {
        res = await _client
            .send(http.Request('GET', asset.url))
            .timeout(const Duration(seconds: 30));
      } catch (_) {
        throw const UpdateException(
          'Could not download the update. Check your connection.',
        );
      }
      if (res.statusCode != 200) {
        throw UpdateException(
          'Could not download the update (error ${res.statusCode}).',
        );
      }
      try {
        await for (final chunk in res.stream.timeout(
          const Duration(seconds: 60),
        )) {
          if (cancelled?.call() ?? false) throw const DownloadCancelled();
          received += chunk.length;
          if (received > asset.size) break;
          hash.add(chunk);
          out.add(chunk);
          onProgress?.call(received / asset.size);
        }
      } on UpdateException {
        rethrow;
      } catch (_) {
        throw const UpdateException(
          'The download stopped. Check your connection and try again.',
        );
      }
      if (received != asset.size) {
        throw const UpdateException(
          'The download was not the expected size. Try again.',
        );
      }
      hash.close();
      final digest = _hex((await hash.hash()).bytes);
      if (digest != sha256.toLowerCase()) {
        throw const UpdateException(
          "The download doesn't match the release's checksum, so it was "
          'deleted. Try again.',
        );
      }
      ok = true;
    } finally {
      await out.close();
      if (!ok && to.existsSync()) await to.delete();
    }
  }

  void close() => _client.close();
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// How handing an APK to Android's installer went.
enum InstallStart {
  /// Android took the update and asks the user to confirm it.
  started,

  /// Worthly isn't allowed to install apps yet. Android's settings page
  /// for that was opened.
  needsPermission,
}

/// What Android's installer reported after it took the update.
enum InstallOutcome {
  /// The user said no on Android's confirmation.
  cancelled,

  /// The update is signed with a different key from the installed app.
  conflict,

  /// Not enough free space.
  storage,

  /// The update doesn't run on this device's Android version.
  incompatible,

  /// Something on the device, such as a work profile policy, blocked it.
  blocked,

  /// Any other failure.
  failed,
}

/// Hands updates to the operating system. Kept behind an interface so
/// tests can replace it.
abstract class UpdateInstaller {
  /// Whether Worthly may install apps right now (Android only).
  Future<bool> canInstall();

  /// Hands the APK at [path] to Android's installer.
  Future<InstallStart> install(String path);

  /// What the installer reports later, after [install] answered
  /// [InstallStart.started].
  Stream<InstallOutcome> get outcomes;

  /// Opens a release page in the browser.
  Future<void> openPage(Uri page);

  /// Where downloads are kept until the next start.
  Future<Directory> downloadDir();
}

/// Where the update stands.
enum UpdateStatus {
  /// Not checked yet, or checking was turned off.
  idle,
  checking,
  upToDate,

  /// The check failed. [Updater.message] says why.
  checkFailed,

  /// A newer release is out: [Updater.release].
  available,
  downloading,

  /// Android has the update and asks the user to confirm.
  installing,

  /// Worthly has to be allowed to install apps first.
  needsPermission,

  /// The download or the install failed. [Updater.message] says why.
  failed,
}

/// The update flow the screens show. Nothing here is saved: a new start
/// checks again.
class Updater extends ChangeNotifier {
  Updater({
    required this.source,
    required this.installer,
    String current = appVersion,
    UpdatePlatform? platform,
    DateTime Function()? clock,
    this.checkEvery = const Duration(hours: 24),
  }) : current = Version.tryParse(current) ?? const Version(0, 0, 0),
       platform = platform ?? UpdatePlatform.current,
       clock = clock ?? DateTime.now {
    _outcomes = installer.outcomes.listen(_onOutcome);
  }

  final ReleaseSource source;
  final UpdateInstaller installer;

  /// The version that is running.
  final Version current;
  final UpdatePlatform? platform;
  final DateTime Function() clock;

  /// How often an automatic check runs while the app stays open.
  final Duration checkEvery;

  late final StreamSubscription<InstallOutcome> _outcomes;

  UpdateStatus status = UpdateStatus.idle;

  /// The newer release, while one is known.
  Release? release;

  /// Why the last step failed or stopped, to show the user.
  String? message;

  /// From 0 to 1 while downloading.
  double progress = 0;

  DateTime? lastChecked;

  /// The user closed the notice for [release]. It shows again next start.
  bool dismissed = false;

  /// A checked download waiting to be installed.
  File? _apk;

  /// Counts downloads, so one that was cancelled can tell.
  int _attempt = 0;

  /// The download under way or being wound up after a cancel. A new one
  /// waits for it, so the old one can't delete the new one's file.
  Future<void>? _download;

  /// Whether this platform installs updates in the app. Elsewhere the
  /// release page opens.
  bool get installsHere => platform == UpdatePlatform.android;

  bool get busy =>
      status == UpdateStatus.checking ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.installing;

  /// Whether to show the notice on the Log. A download under way always
  /// shows there, so its progress can be seen when the dialog is closed.
  bool get showNotice =>
      release != null && (!dismissed || status == UpdateStatus.downloading);

  void _set(UpdateStatus s, {String? message}) {
    status = s;
    this.message = message;
    notifyListeners();
  }

  /// Asks GitHub for the latest release.
  Future<void> check() async {
    if (busy) return;
    _set(UpdateStatus.checking);
    try {
      final r = await source.latest();
      lastChecked = clock();
      if (r.version > current) {
        if (r.tag != release?.tag) {
          dismissed = false;
          _apk = null;
        }
        release = r;
        _set(UpdateStatus.available);
      } else {
        release = null;
        _set(UpdateStatus.upToDate);
      }
    } on UpdateException catch (e) {
      lastChecked = clock();
      _set(
        release == null ? UpdateStatus.checkFailed : UpdateStatus.available,
        message: e.message,
      );
    }
  }

  /// Checks unless the last check was less than [checkEvery] ago.
  Future<void> checkIfDue() async {
    final last = lastChecked;
    if (last != null && clock().difference(last) < checkEvery) return;
    await check();
  }

  /// Hides the notice until the next start, or until a newer release.
  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  /// Forgets the release, when checking is turned off.
  void clear() {
    if (busy) return;
    release = null;
    message = null;
    lastChecked = null;
    _set(UpdateStatus.idle);
  }

  /// On Android, downloads the update, checks it against the release's
  /// SHA256SUMS.txt and hands it to Android's installer, which asks the
  /// user to confirm. Elsewhere, opens the release page.
  Future<void> update() async {
    final r = release;
    if (r == null || busy) return;
    final asset = installsHere ? r.assetFor(platform!) : null;
    final sums = r.checksums;
    if (asset == null || sums == null) {
      await installer.openPage(r.page);
      return;
    }
    if (_apk != null && _apk!.existsSync()) {
      await _install();
      return;
    }
    await _download;
    if (busy || release != r) return;
    final attempt = ++_attempt;
    bool stale() => attempt != _attempt;
    progress = 0;
    _set(UpdateStatus.downloading);
    final run = _fetch(asset, sums, stale);
    _download = run.then<void>((_) {}, onError: (Object _) {});
    final File file;
    try {
      file = await run;
    } on UpdateException catch (e) {
      if (!stale()) _set(UpdateStatus.failed, message: e.message);
      return;
    } on FileSystemException {
      if (!stale()) {
        _set(
          UpdateStatus.failed,
          message: 'Could not save the update. Check that there is free space.',
        );
      }
      return;
    }
    if (stale()) {
      // Cancelled just as it finished.
      if (file.existsSync()) await file.delete();
      return;
    }
    _apk = file;
    await _install();
  }

  Future<File> _fetch(
    ReleaseAsset asset,
    ReleaseAsset sums,
    bool Function() stale,
  ) async {
    final expected = parseChecksums(await source.fetchText(sums))[asset.name];
    if (stale()) throw const DownloadCancelled();
    if (expected == null) {
      throw UpdateException('The release has no checksum for ${asset.name}.');
    }
    final dir = await installer.downloadDir();
    final file = File('${dir.path}${Platform.pathSeparator}${asset.name}');
    await source.download(
      asset,
      file,
      sha256: expected,
      cancelled: stale,
      onProgress: (p) {
        if (stale()) return;
        progress = p;
        notifyListeners();
      },
    );
    return file;
  }

  /// Stops the download. The update stays on offer.
  void cancel() {
    if (status != UpdateStatus.downloading) return;
    _attempt++;
    progress = 0;
    _set(UpdateStatus.available);
  }

  Future<void> _install() async {
    _set(UpdateStatus.installing);
    try {
      switch (await installer.install(_apk!.path)) {
        case InstallStart.started:
          break;
        case InstallStart.needsPermission:
          _set(
            UpdateStatus.needsPermission,
            message:
                'Allow Worthly to install apps in the settings that opened, '
                'then come back.',
          );
      }
    } catch (_) {
      _set(
        UpdateStatus.failed,
        message: "Android's installer could not be opened.",
      );
    }
  }

  /// Called when the app comes back to the front: picks the install up
  /// again after the user allowed it, and runs a check that is due.
  Future<void> resumed({required bool automatic}) async {
    if (status == UpdateStatus.needsPermission && _apk != null) {
      if (await installer.canInstall()) {
        await _install();
      } else {
        _set(
          UpdateStatus.available,
          message:
              'Worthly is not allowed to install apps yet, so the update '
              'was not installed.',
        );
      }
      return;
    }
    if (automatic && !busy) await checkIfDue();
  }

  void _onOutcome(InstallOutcome o) {
    switch (o) {
      case InstallOutcome.cancelled:
        _set(UpdateStatus.available, message: 'The update was cancelled.');
      case InstallOutcome.conflict:
        _set(
          UpdateStatus.failed,
          message:
              "Android didn't install the update because it is signed with a "
              'different key from the Worthly on this device. Worthly 1.0.0 '
              'was signed with a test key. Save a backup, uninstall Worthly, '
              'install the new version from the release page, then restore '
              'the backup.',
        );
      case InstallOutcome.storage:
        _set(
          UpdateStatus.failed,
          message: 'There is not enough free space for the update.',
        );
      case InstallOutcome.incompatible:
        _set(
          UpdateStatus.failed,
          message: "This update doesn't run on this device's Android version.",
        );
      case InstallOutcome.blocked:
        _set(
          UpdateStatus.failed,
          message: 'Something on this device blocked the update.',
        );
      case InstallOutcome.failed:
        _set(
          UpdateStatus.failed,
          message: "Android couldn't install the update.",
        );
    }
  }

  /// Deletes downloads left from an earlier start.
  Future<void> cleanUp() async {
    try {
      final dir = await installer.downloadDir();
      if (dir.existsSync()) await dir.delete(recursive: true);
    } catch (_) {
      // A leftover file only takes space; the next start tries again.
    }
  }

  @override
  void dispose() {
    unawaited(_outcomes.cancel());
    super.dispose();
  }
}
