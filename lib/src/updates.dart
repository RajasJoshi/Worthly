// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Checks GitHub for a newer release of Worthly, shows what changed and,
/// on Android, downloads the new APK, checks it and hands it to Android's
/// installer. On Windows, macOS and Linux it opens the release page.
///
/// On Android the app asks before it installs: a pop-up offers the new
/// version, and once the user says yes, a full-screen overlay pauses the
/// app while the update is downloaded, checked and installed. With
/// downloads ahead on, the app and a daily background job download a new
/// release on Wi-Fi beforehand, so installing is quick. Neither installs
/// without the user's yes. See android/app/src/main/kotlin/.../AutoUpdates.kt.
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

/// Whether [file] exists with [size] bytes and the SHA-256 [sha256].
Future<bool> fileMatches(File file, int size, String sha256) async {
  try {
    if (!file.existsSync() || file.lengthSync() != size) return false;
    final hash = Sha256().toSync().newHashSink();
    await for (final chunk in file.openRead()) {
      hash.add(chunk);
    }
    hash.close();
    return _hex((await hash.hash()).bytes) == sha256.toLowerCase();
  } on FileSystemException {
    return false;
  }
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

  /// Hands the APK at [path] to Android's installer, which shows its
  /// standard dialog asking the user to confirm the update.
  Future<InstallStart> install(String path);

  /// Whether the network in use may cost money, such as mobile data.
  /// True when it can't tell.
  Future<bool> meteredNetwork();

  /// Turns the daily background download on or off (Android only). It
  /// never installs.
  Future<void> setBackgroundDownloads(bool on);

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

  /// The update is downloaded and checked, and waits for the user to
  /// install it.
  ready,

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

  /// Whether to download a new release before the user asks for it, on
  /// networks that don't cost money. Set with [setDownloadAhead].
  bool downloadAhead = false;

  /// The pop-up for [release] was shown, or the user acted on it. It shows
  /// again after the next check that finds the release.
  bool _asked = false;

  /// The user said yes to installing: the overlay shows until the install
  /// starts, fails or is cancelled.
  bool _confirmed = false;

  /// A checked download waiting to be installed.
  File? _apk;

  /// Counts downloads, so one that was cancelled can tell.
  int _attempt = 0;

  /// The download under way or being wound up after a cancel, null when
  /// there is none. A new one waits for it, so the old one can't delete the
  /// new one's file.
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

  /// Whether to ask the user, in a pop-up, to install [release] (Android
  /// only). Call [markAsked] when showing it.
  bool get shouldAsk =>
      installsHere &&
      release != null &&
      !_asked &&
      !dismissed &&
      !_confirmed &&
      (status == UpdateStatus.available ||
          status == UpdateStatus.ready ||
          status == UpdateStatus.downloading);

  void markAsked() => _asked = true;

  /// Whether the full-screen overlay covers and pauses the app: from the
  /// user's yes until the install starts, or until a failure was seen.
  bool get pausing =>
      _confirmed &&
      (status == UpdateStatus.downloading ||
          status == UpdateStatus.installing ||
          status == UpdateStatus.needsPermission ||
          status == UpdateStatus.failed);

  /// Closes the overlay after a failure, or while Android waits for the
  /// user to allow installs. The update stays on offer.
  void closeOverlay() {
    if (!_confirmed) return;
    _confirmed = false;
    if (status == UpdateStatus.needsPermission) {
      _set(UpdateStatus.available, message: 'The update was not installed.');
    } else {
      notifyListeners();
    }
  }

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
        _asked = false;
        if (_apk != null && _apk!.existsSync()) {
          _set(UpdateStatus.ready);
        } else {
          _set(UpdateStatus.available);
          if (downloadAhead) await _prefetch();
        }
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

  /// Turns downloading ahead on or off, here and in Android's background
  /// job. Turning it on downloads an update that is already on offer.
  Future<void> setDownloadAhead(bool on) async {
    downloadAhead = on;
    if (!installsHere) return;
    try {
      await installer.setBackgroundDownloads(on);
    } catch (_) {
      // The app still downloads ahead while it is open.
    }
    if (on && status == UpdateStatus.available) await _prefetch();
  }

  /// Downloads the update without installing it, when downloading ahead is
  /// on. On a network that may cost money it only picks up a download that
  /// is already saved, such as one the background job left.
  Future<void> _prefetch() async {
    if (!downloadAhead || !installsHere) return;
    bool metered;
    try {
      metered = await installer.meteredNetwork();
    } catch (_) {
      metered = true;
    }
    await _get(install: false, onlyIfSaved: metered);
  }

  /// Hides the notice until the next start, or until a newer release.
  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  /// Forgets the release, when checking is turned off.
  void clear() {
    if (busy) return;
    _confirmed = false;
    release = null;
    message = null;
    lastChecked = null;
    _set(UpdateStatus.idle);
  }

  /// The user's yes. On Android, the overlay pauses the app while the
  /// update is downloaded (unless it already is), checked against the
  /// release's SHA256SUMS.txt and handed to Android's installer. A
  /// download ahead that is under way carries on and installs when done.
  /// Elsewhere, opens the release page.
  Future<void> update() async {
    if (release == null) return;
    final downloading = status == UpdateStatus.downloading;
    if (busy && !downloading) return;
    _asked = true;
    if (installsHere) _confirmed = true;
    if (downloading) {
      notifyListeners();
      return;
    }
    await _get(install: true);
  }

  /// Gets the checked APK, from an earlier download when it is still there,
  /// then installs it or, when [install] is false, leaves it ready. With
  /// [onlyIfSaved] it downloads nothing.
  Future<void> _get({required bool install, bool onlyIfSaved = false}) async {
    final r = release;
    if (r == null || busy) return;
    final asset = installsHere ? r.assetFor(platform!) : null;
    final sums = r.checksums;
    if (asset == null || sums == null) {
      if (install) {
        _confirmed = false;
        notifyListeners();
        await installer.openPage(r.page);
      }
      return;
    }
    // A download under way is finished first, so the old one can't delete
    // the new one's file, and an automatic one that just finished is used.
    final earlier = _download;
    if (earlier != null) await earlier;
    if (busy || release != r) return;
    if (_apk != null && _apk!.existsSync()) {
      install || _confirmed ? await _install() : _set(UpdateStatus.ready);
      return;
    }
    final attempt = ++_attempt;
    bool stale() => attempt != _attempt;
    progress = 0;
    // An automatic download shows only once bytes start to arrive, so a
    // saved file or a skipped download doesn't flash a progress bar.
    if (install) _set(UpdateStatus.downloading);
    final run = _fetch(
      asset,
      sums,
      stale,
      onlyIfSaved: onlyIfSaved,
      starting: () {
        if (!stale() && status != UpdateStatus.downloading) {
          _set(UpdateStatus.downloading);
        }
      },
    );
    late final Future<void> winding;
    winding = run.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_download, winding)) _download = null;
    });
    _download = winding;
    final File? file;
    try {
      file = await run;
    } on UpdateException catch (e) {
      if (!stale()) _failed(e.message, wanted: install || _confirmed);
      return;
    } on FileSystemException {
      if (!stale()) {
        _failed(
          'Could not save the update. Check that there is free space.',
          wanted: install || _confirmed,
        );
      }
      return;
    }
    if (stale()) {
      // Cancelled just as it finished.
      if (file != null && file.existsSync()) await file.delete();
      return;
    }
    if (file == null) {
      // Nothing saved, and downloading had to wait for a free network.
      if (status != UpdateStatus.available) _set(UpdateStatus.available);
      return;
    }
    _apk = file;
    install || _confirmed ? await _install() : _set(UpdateStatus.ready);
  }

  /// A failed download the user asked for shows as failed, in the overlay.
  /// One that was only ahead of time leaves the update on offer.
  void _failed(String text, {required bool wanted}) => wanted
      ? _set(UpdateStatus.failed, message: text)
      : _set(UpdateStatus.available, message: text);

  /// The checked APK: the saved one when its size and SHA-256 still match,
  /// otherwise a new download. Null when [onlyIfSaved] and none is saved.
  Future<File?> _fetch(
    ReleaseAsset asset,
    ReleaseAsset sums,
    bool Function() stale, {
    bool onlyIfSaved = false,
    void Function()? starting,
  }) async {
    final expected = parseChecksums(await source.fetchText(sums))[asset.name];
    if (stale()) throw const DownloadCancelled();
    if (expected == null) {
      throw UpdateException('The release has no checksum for ${asset.name}.');
    }
    final dir = await installer.downloadDir();
    final file = File('${dir.path}${Platform.pathSeparator}${asset.name}');
    if (await fileMatches(file, asset.size, expected)) return file;
    if (onlyIfSaved) return null;
    if (stale()) throw const DownloadCancelled();
    starting?.call();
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
    _confirmed = false;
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
        _confirmed = false;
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
        _confirmed = false;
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

  /// Deletes downloads left from an earlier start, except an APK of a
  /// release newer than this one, which the next check can use instead of
  /// downloading again. A partial download younger than an hour may still
  /// be under way in the background job, so it stays too.
  Future<void> cleanUp() async {
    try {
      final dir = await installer.downloadDir();
      if (!dir.existsSync()) return;
      for (final f in dir.listSync()) {
        final name = f.uri.pathSegments.lastWhere((p) => p.isNotEmpty);
        if (f is File && _keep(name, f)) continue;
        await f.delete(recursive: true);
      }
    } catch (_) {
      // A leftover file only takes space; the next start tries again.
    }
  }

  bool _keep(String name, File f) {
    if (name.endsWith('.part')) {
      return clock().difference(f.lastModifiedSync()) <
          const Duration(hours: 1);
    }
    final p = platform;
    if (p == null || !name.endsWith(p.suffix)) return false;
    final tag = name.substring(0, name.length - p.suffix.length);
    if (!tag.startsWith('worthly-')) return false;
    final v = Version.tryParse(tag.substring('worthly-'.length));
    return v != null && v > current;
  }

  @override
  void dispose() {
    unawaited(_outcomes.cancel());
    super.dispose();
  }
}
