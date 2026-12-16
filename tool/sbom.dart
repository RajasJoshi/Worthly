// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Writes the app's software bill of materials (SBOM).
///
///     flutter pub get
///     dart run tool/sbom.dart [--ref v1.0.2] [--gradle deps.txt]
///         [--platform linux --artifact worthly-v1.0.2-linux-x64.tar.gz]
///         [--podfile-lock Podfile.lock] [--package-resolved Package.resolved]
///         [--cyclonedx build/sbom/worthly.cdx.json]
///         [--spdx build/sbom/worthly.spdx.json]
///
/// `--gradle` takes the output of
/// `./gradlew :app:dependencies --configuration releaseRuntimeClasspath`
/// (run in `android/` after a release build) to add the Android libraries.
///
/// `--platform` (android, linux, windows or macos) makes the SBOM for that
/// platform's release: it marks the Flutter plugins that build native code
/// there (from `.flutter-plugins-dependencies`) and, for each `--artifact`
/// (the APK, AAB, zip or tar.gz attached to the release; may be repeated),
/// lists the executables, libraries and other files with code inside it.
/// `--podfile-lock` and `--package-resolved` (may be repeated) add the pods
/// and Swift packages of the macOS build.
///
/// The time in the files is `SOURCE_DATE_EPOCH` if set, otherwise the time
/// of the current commit, so the same commit always gives the same files.
/// See `tool/src/sbom.dart` for what is listed.
library;

import 'dart:convert';
import 'dart:io';

import 'src/sbom.dart';

Future<void> main(List<String> args) async {
  String? ref;
  String? gradlePath;
  String? platform;
  final artifactPaths = <String>[];
  String? podfileLockPath;
  final packageResolvedPaths = <String>[];
  var cyclonedxPath = 'build/sbom/worthly.cdx.json';
  var spdxPath = 'build/sbom/worthly.spdx.json';
  for (var i = 0; i < args.length; i++) {
    final value = i + 1 < args.length ? args[i + 1] : null;
    switch (args[i]) {
      case '--ref' when value != null:
        ref = value;
      case '--gradle' when value != null:
        gradlePath = value;
      case '--platform' when value != null:
        if (!releasePlatforms.contains(value)) {
          stderr.writeln(
            '--platform must be one of ${releasePlatforms.join(', ')}.',
          );
          exit(2);
        }
        platform = value;
      case '--artifact' when value != null:
        artifactPaths.add(value);
      case '--podfile-lock' when value != null:
        podfileLockPath = value;
      case '--package-resolved' when value != null:
        packageResolvedPaths.add(value);
      case '--cyclonedx' when value != null:
        cyclonedxPath = value;
      case '--spdx' when value != null:
        spdxPath = value;
      default:
        stderr.writeln('Unknown or incomplete option: ${args[i]}');
        exit(2);
    }
    i++;
  }
  if (platform == null &&
      (artifactPaths.isNotEmpty ||
          podfileLockPath != null ||
          packageResolvedPaths.isNotEmpty)) {
    stderr.writeln('--artifact and the macOS options need --platform.');
    exit(2);
  }

  final sdk = SdkInfo.fromFlutterVersionJson(
    await _run('flutter', ['--version', '--machine']),
  );
  final lock = parseLockfile(File('pubspec.lock').readAsStringSync());
  final dart = parsePubDeps(
    await _run('dart', ['pub', 'deps', '--json']),
    sdk: sdk,
    hashes: lock.hashes,
    hostedUrls: lock.hostedUrls,
    licenses: _licenses(),
  );

  GradleGraph? gradle;
  if (gradlePath != null) {
    gradle = parseGradleTree(File(gradlePath).readAsStringSync());
    if (gradle.artifacts.isEmpty) {
      stderr.writeln('No Android libraries found in $gradlePath.');
      exit(1);
    }
  }

  final nativePlugins = platform == null
      ? <String>{}
      : parseNativePlugins(
          File('.flutter-plugins-dependencies').readAsStringSync(),
          platform,
        );
  final releaseFiles = [
    for (final path in artifactPaths)
      readReleaseFile(
        path.split(RegExp(r'[/\\]')).last,
        File(path).readAsBytesSync(),
        platform: platform!,
        nativePlugins: nativePlugins,
      ),
  ];
  final nativeByPurl = <String, NativePackage>{
    if (podfileLockPath != null)
      for (final n in parsePodfileLock(
        File(podfileLockPath).readAsStringSync(),
      ))
        n.purl: n,
    for (final path in packageResolvedPaths)
      for (final n in parsePackageResolved(File(path).readAsStringSync()))
        n.purl: n,
  };
  final nativePackages = nativeByPurl.values.toList()
    ..sort((a, b) => a.purl.compareTo(b.purl));

  final commit =
      Platform.environment['GITHUB_SHA'] ??
      (await _run('git', ['rev-parse', 'HEAD'], optional: true)).trim();
  final server = Platform.environment['GITHUB_SERVER_URL'];
  final repo = Platform.environment['GITHUB_REPOSITORY'];
  final input = SbomInput(
    dart: dart,
    sdk: sdk,
    gradle: gradle,
    ref: ref,
    commit: commit.isEmpty ? null : commit,
    repositoryUrl: server != null && repo != null
        ? '$server/$repo'
        : 'https://github.com/RajasJoshi/worthly',
    timestamp: await _timestamp(),
    rootLicense: detectLicense(File('LICENSE').readAsStringSync()),
    platform: platform,
    releaseFiles: releaseFiles,
    nativePlugins: nativePlugins,
    nativePackages: nativePackages,
  );

  for (final (path, json) in [
    (cyclonedxPath, toCycloneDx(input)),
    (spdxPath, toSpdx(input)),
  ]) {
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(encodeJson(json));
    stdout.writeln('Wrote $path');
  }
  final unknown = [
    for (final p in dart.packages.values)
      if (p.license == null) p.name,
  ];
  stdout.writeln(
    '${dart.packages.length} Dart packages'
    '${gradle == null ? '' : ', ${gradle.artifacts.length} Android libraries'}'
    '${nativePackages.isEmpty ? '' : ', ${nativePackages.length} pods and Swift packages'}.',
  );
  if (unknown.isNotEmpty) {
    stdout.writeln('Licence not worked out for: ${unknown.join(', ')}');
  }
  if (platform != null) {
    final plugins = nativePlugins.toList()..sort();
    stdout.writeln(
      'Plugins with native code on $platform: '
      '${plugins.isEmpty ? 'none' : plugins.join(', ')}.',
    );
  }
  final github = Platform.environment['GITHUB_ACTIONS'] == 'true';
  for (final f in releaseFiles) {
    stdout.writeln('${f.name}: ${f.contents.length} files with code.');
    for (final b in f.contents) {
      final from = b.owner == null
          ? 'not known'
          : b.ownerGuessed
          ? '${b.owner} (from the file name)'
          : b.owner;
      stdout.writeln('  ${b.path} (${b.kind}, ${b.size} bytes): $from');
      if (b.owner == null && github) {
        stdout.writeln(
          '::warning::${f.name} has ${b.path}, and the SBOM does not know '
          'what it is built from. See docs/RELEASING.md.',
        );
      }
    }
  }
}

Future<String> _run(
  String command,
  List<String> args, {
  bool optional = false,
}) async {
  final result = await Process.run(command, args, runInShell: true);
  if (result.exitCode != 0) {
    if (optional) return '';
    stderr
      ..writeln('$command ${args.join(' ')} failed:')
      ..writeln(result.stderr);
    exit(1);
  }
  return result.stdout as String;
}

Future<DateTime> _timestamp() async {
  final epoch =
      Platform.environment['SOURCE_DATE_EPOCH'] ??
      (await _run('git', ['log', '-1', '--format=%ct'], optional: true)).trim();
  final seconds = int.tryParse(epoch);
  return seconds == null
      ? DateTime.now().toUtc()
      : DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

/// Licences of the packages in `.dart_tool/package_config.json`, read from
/// each package's licence file. Packages in the Flutter SDK that have no
/// licence file of their own are under the SDK's licence.
Map<String, String?> _licenses() {
  final configFile = File('.dart_tool/package_config.json');
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final flutterRoot = config['flutterRoot'] as String?;
  String? read(Directory dir) {
    for (final name in ['LICENSE', 'LICENSE.md', 'LICENSE.txt', 'COPYING']) {
      final f = File('${dir.path}/$name');
      if (f.existsSync()) return detectLicense(f.readAsStringSync());
    }
    return null;
  }

  final sdkLicense = flutterRoot == null
      ? null
      : read(Directory.fromUri(Uri.parse(flutterRoot)));
  return {
    for (final p in config['packages'] as List<Object?>)
      if (p case {'name': final String name, 'rootUri': final String root})
        name: () {
          final dir = Directory.fromUri(configFile.absolute.uri.resolve(root));
          final found = read(dir);
          final inSdk =
              flutterRoot != null && dir.uri.toString().startsWith(flutterRoot);
          // sky_engine bundles the engine's many licences; leave it unknown.
          if (found == null && inSdk && name != 'sky_engine') return sdkLicense;
          return found;
        }(),
  };
}
