// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Reads what a release file ships, for the SBOM of one platform: the
/// executables, libraries and other files with code inside the APK, AAB,
/// zip or tar.gz, and the native packages the macOS build pulls in.
///
/// Everything here is plain functions so it can be tested; `tool/sbom.dart`
/// reads the files from disk.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/dart.dart' show DartSha256;

/// The platforms the Release workflow builds.
const releasePlatforms = ['android', 'linux', 'windows', 'macos'];

/// A file attached to the release, such as `worthly-v1.2.0-linux-x64.tar.gz`.
class ReleaseFile {
  const ReleaseFile({
    required this.name,
    required this.sha256,
    required this.size,
    required this.contents,
  });

  final String name;
  final String sha256;
  final int size;

  /// The files with code inside it.
  final List<BundledFile> contents;
}

/// One file with code inside a release file.
class BundledFile {
  const BundledFile({
    required this.path,
    required this.sha256,
    required this.size,
    required this.kind,
    this.owner,
    this.ownerGuessed = false,
  });

  /// The path inside the release file, with `/` separators.
  final String path;
  final String sha256;
  final int size;

  /// What the file is, such as `ELF` or `ICU data`.
  final String kind;

  /// What the file is built from: [appOwner], [flutterOwner], the name of a
  /// Flutter plugin, or null when it could not be worked out.
  final String? owner;

  /// True when [owner] is a plugin whose name is only part of the file name
  /// (such as `jni` for `libdartjni.so`), rather than the whole of it.
  final bool ownerGuessed;
}

/// [BundledFile.owner] for the app's own code (its executable and the
/// compiled Dart code of the app and all its Dart packages).
const appOwner = 'app';

/// [BundledFile.owner] for the Flutter engine.
const flutterOwner = 'flutter';

/// The Flutter plugins that build native code for [platform], from the
/// `.flutter-plugins-dependencies` file that `flutter pub get` writes.
/// Plugins with only Dart code and test-only plugins are left out.
Set<String> parseNativePlugins(String text, String platform) {
  final json = jsonDecode(text) as Map<String, Object?>;
  final plugins = json['plugins'] as Map<String, Object?>? ?? const {};
  return {
    for (final p in plugins[platform] as List<Object?>? ?? const [])
      if (p case {'name': final String name}
          when (p as Map<String, Object?>)['native_build'] != false &&
              p['dev_dependency'] != true)
        name,
  };
}

/// What the file at [path] in a release file is built from. See
/// [BundledFile.owner]. Returns the owner and whether it was guessed from
/// part of the file name.
(String?, bool) ownerOfBundledFile(
  String path, {
  required String platform,
  required Set<String> nativePlugins,
}) {
  final segments = path.split('/');
  final base = segments.last;
  final parent = segments.length > 1 ? segments[segments.length - 2] : '';

  const engineFiles = {
    'libflutter.so',
    'libflutter_linux_gtk.so',
    'flutter_windows.dll',
    'icudtl.dat',
  };
  if (engineFiles.contains(base) ||
      segments.contains('FlutterMacOS.framework') ||
      segments.contains('Flutter.framework')) {
    return (flutterOwner, false);
  }

  final isApp = switch (platform) {
    'android' =>
      base == 'libapp.so' || RegExp(r'^classes\d*\.dex$').hasMatch(base),
    'linux' => base == 'libapp.so' || (parent != 'lib' && !base.contains('.')),
    'windows' => base == 'app.so' || base.toLowerCase().endsWith('.exe'),
    'macos' => segments.contains('App.framework') || parent == 'MacOS',
    _ => false,
  };
  if (isApp) return (appOwner, false);

  // A macOS plugin is a framework named after its pod, which is the plugin.
  for (final s in segments) {
    if (s.endsWith('.framework')) {
      final name = s.substring(0, s.length - '.framework'.length);
      if (nativePlugins.contains(name)) return (name, false);
    }
  }

  // Linux and Windows plugins are named lib<plugin>_plugin.so and
  // <plugin>_plugin.dll; plugins may also bundle libraries of their own.
  var stem = base.replaceFirst(RegExp(r'\.(so(\.[0-9.]+)?|dll|dylib)$'), '');
  if (stem.startsWith('lib')) stem = stem.substring(3);
  stem = stem.replaceFirst(RegExp(r'_plugin$'), '');
  if (nativePlugins.contains(stem)) return (stem, false);
  final partial = [
    for (final p in nativePlugins)
      if (stem.contains(p)) p,
  ];
  if (partial.length == 1) return (partial.single, true);
  return (null, false);
}

/// What kind of file with code [bytes] holds, from its first bytes, or
/// null when it holds none (images, fonts, assets and so on).
String? fileKind(String path, Uint8List bytes, {required String platform}) {
  final base = path.split('/').last;
  if (base == 'icudtl.dat') return 'ICU data';
  if (bytes.length < 4) return null;
  final magic = bytes[0] << 24 | bytes[1] << 16 | bytes[2] << 8 | bytes[3];
  if (magic == 0x7f454c46) return 'ELF';
  if (bytes[0] == 0x4d && bytes[1] == 0x5a) return 'PE';
  if (const {0xfeedface, 0xfeedfacf, 0xcefaedfe, 0xcffaedfe}.contains(magic)) {
    return 'Mach-O';
  }
  // 0xcafebabe is also how a Java class file starts, so only on macOS.
  if (magic == 0xcafebabe && platform == 'macos') return 'Mach-O';
  if (magic == 0x6465780a) return 'DEX';
  return null;
}

/// Opens a release file: a zip (also an APK or AAB) or a tar.gz.
Archive decodeReleaseFile(String name, Uint8List bytes) {
  if (name.endsWith('.tar.gz') || name.endsWith('.tgz')) {
    return TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
  }
  return ZipDecoder().decodeBytes(bytes);
}

String sha256Hex(List<int> bytes) => [
  for (final b in const DartSha256().hashSync(bytes).bytes)
    b.toRadixString(16).padLeft(2, '0'),
].join();

/// Reads a release file and lists the files with code in it, sorted by
/// path. Links are skipped, since the file they point to is listed.
ReleaseFile readReleaseFile(
  String name,
  Uint8List bytes, {
  required String platform,
  required Set<String> nativePlugins,
}) {
  final contents = <BundledFile>[];
  for (final entry in decodeReleaseFile(name, bytes)) {
    if (!entry.isFile || entry.isSymbolicLink || entry.isHardLink) continue;
    final data = entry.readBytes();
    if (data == null) continue;
    final path = entry.name.replaceAll(r'\', '/');
    final kind = fileKind(path, data, platform: platform);
    if (kind == null) continue;
    final (owner, guessed) = ownerOfBundledFile(
      path,
      platform: platform,
      nativePlugins: nativePlugins,
    );
    contents.add(
      BundledFile(
        path: path,
        sha256: sha256Hex(data),
        size: data.length,
        kind: kind,
        owner: owner,
        ownerGuessed: guessed,
      ),
    );
  }
  contents.sort((a, b) => a.path.compareTo(b.path));
  return ReleaseFile(
    name: name,
    sha256: sha256Hex(bytes),
    size: bytes.length,
    contents: contents,
  );
}

/// A package from a native package manager: a CocoaPods pod or a Swift
/// package, as the macOS build resolved it.
class NativePackage {
  const NativePackage({
    required this.name,
    required this.version,
    required this.purl,
    required this.manager,
    this.source,
    this.checksum,
  });

  final String name;
  final String version;
  final String purl;

  /// `CocoaPods` or `Swift Package Manager`.
  final String manager;

  /// Where it was fetched from, such as a git URL, when known.
  final String? source;

  /// The pod's spec checksum from `Podfile.lock` (SHA-1 of the podspec,
  /// not of the code).
  final String? checksum;
}

/// Reads the pods in a `Podfile.lock`. Pods from a local path are left
/// out: those are Flutter itself and the Flutter plugins, which the SBOM
/// lists as Dart packages already.
List<NativePackage> parsePodfileLock(String text) {
  final versions = <String, String>{};
  final local = <String>{};
  final git = <String, String>{};
  final checksums = <String, String>{};
  String? section;
  String? externalPod;
  final pod = RegExp(r'^  - "?([^\s"(/]+)(?:/[^\s"(]+)?"? \(([^)]+)\)"?:?$');
  final external = RegExp(r'^  "?([^\s":]+)"?:$');
  final externalField = RegExp(r'^    :(path|git|podspec):\s*"?([^"]+)"?$');
  final checksum = RegExp(r'^  "?([^\s":]+)"?: ([0-9a-f]{40})$');
  for (final line in const LineSplitter().convert(text)) {
    if (line.isEmpty) continue;
    if (!line.startsWith(' ')) {
      section = line.endsWith(':') ? line.substring(0, line.length - 1) : null;
      externalPod = null;
      continue;
    }
    switch (section) {
      case 'PODS':
        if (pod.firstMatch(line) case final m?) {
          versions.putIfAbsent(m.group(1)!, () => m.group(2)!);
        }
      case 'EXTERNAL SOURCES' || 'CHECKOUT OPTIONS':
        if (external.firstMatch(line) case final m?) {
          externalPod = m.group(1);
        } else if (externalField.firstMatch(line) case final m?
            when externalPod != null) {
          if (m.group(1) == 'path') {
            local.add(externalPod);
          } else if (m.group(1) == 'git') {
            git[externalPod] = m.group(2)!;
          }
        }
      case 'SPEC CHECKSUMS':
        if (checksum.firstMatch(line) case final m?) {
          checksums[m.group(1)!] = m.group(2)!;
        }
    }
  }
  final names = versions.keys.where((n) => !local.contains(n)).toList()..sort();
  return [
    for (final n in names)
      NativePackage(
        name: n,
        version: versions[n]!,
        purl: 'pkg:cocoapods/$n@${versions[n]}',
        manager: 'CocoaPods',
        source: git[n],
        checksum: checksums[n],
      ),
  ];
}

/// Reads the remote packages in a Swift `Package.resolved` (format 1, 2 or
/// 3). Local packages are left out.
List<NativePackage> parsePackageResolved(String text) {
  final json = jsonDecode(text) as Map<String, Object?>;
  final pins =
      json['pins'] as List<Object?>? ??
      (json['object'] as Map<String, Object?>?)?['pins'] as List<Object?>? ??
      const [];
  final found = <NativePackage>[];
  for (final p in pins.cast<Map<String, Object?>>()) {
    final kind = p['kind'] as String?;
    if (kind != null && kind != 'remoteSourceControl') continue;
    final location = (p['location'] ?? p['repositoryURL']) as String?;
    final state = p['state'] as Map<String, Object?>? ?? const {};
    final version = (state['version'] ?? state['revision']) as String?;
    if (location == null || version == null) continue;
    final uri = Uri.tryParse(location);
    if (uri == null || uri.host.isEmpty) continue;
    final path = uri.path.replaceFirst(RegExp(r'\.git$'), '');
    final name = '${uri.host}$path';
    found.add(
      NativePackage(
        name: name,
        version: version,
        purl: 'pkg:swift/$name@$version',
        manager: 'Swift Package Manager',
        source: location,
      ),
    );
  }
  found.sort((a, b) => a.purl.compareTo(b.purl));
  return found;
}
