// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Builds a software bill of materials (SBOM) for the app, in CycloneDX 1.6
/// and SPDX 2.3 JSON. `tool/sbom.dart` gathers the inputs and writes the
/// files; everything here is plain functions so it can be tested.
///
/// What is listed:
///
/// - the app itself, with the Flutter and Dart SDKs it is built with;
/// - every Dart package the app uses at run time (dev dependencies such as
///   test libraries are left out, since they are not in the app), with the
///   SHA-256 of the archive from `pubspec.lock` and the licence found in the
///   package's licence file. The list is the same on every platform, so it
///   also has plugin packages that only another platform uses;
/// - when given the output of Gradle's `dependencies` task, the Android
///   libraries (Maven artifacts) that Flutter plugins pull in;
/// - for one platform's release (see `bundle.dart`): which Flutter plugins
///   build native code there, the pods and Swift packages of the macOS
///   build, and each release file with the executables, libraries and other
///   files with code inside it, their SHA-256 and what each is built from.
///
/// What is not listed: libraries built into the Flutter engine, and system
/// libraries the app loads from the device or computer. The CycloneDX file
/// says so in its `compositions` and properties.
library;

import 'dart:convert';

import 'package:cryptography/dart.dart' show DartSha256;

import 'bundle.dart';

export 'bundle.dart';

/// One Dart package, from `dart pub deps --json` and `pubspec.lock`.
class DartPackage {
  DartPackage({
    required this.name,
    required this.version,
    required this.source,
    required this.dependencies,
    this.sha256,
    this.hostedUrl,
    this.license,
  });

  final String name;

  /// For packages that come with the Flutter SDK (`source == 'sdk'`), the
  /// Flutter version, since pub reports them as 0.0.0.
  final String version;

  /// `hosted`, `sdk`, `git`, `path` or `root`.
  final String source;
  final List<String> dependencies;

  /// SHA-256 of the package archive, as recorded in `pubspec.lock`.
  final String? sha256;

  /// The pub server it came from, such as `https://pub.dev`.
  final String? hostedUrl;

  /// SPDX licence ID, or null when it could not be worked out.
  final String? license;

  bool get isSdk => source == 'sdk';
}

/// The Flutter and Dart SDKs, from `flutter --version --machine`.
class SdkInfo {
  const SdkInfo({
    required this.flutterVersion,
    required this.frameworkRevision,
    required this.engineRevision,
    required this.dartVersion,
  });

  factory SdkInfo.fromFlutterVersionJson(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    final dart = (json['dartSdkVersion'] as String? ?? '').split(' ').first;
    return SdkInfo(
      flutterVersion: json['frameworkVersion'] as String? ?? 'unknown',
      frameworkRevision: json['frameworkRevision'] as String? ?? '',
      engineRevision: json['engineRevision'] as String? ?? '',
      dartVersion: dart.isEmpty ? 'unknown' : dart,
    );
  }

  final String flutterVersion;
  final String frameworkRevision;
  final String engineRevision;
  final String dartVersion;
}

/// The Dart packages in the app: the root package and everything it needs
/// at run time.
class DartGraph {
  DartGraph(this.root, this.packages);

  final DartPackage root;

  /// Run-time dependencies, by name, without the root.
  final Map<String, DartPackage> packages;
}

/// Reads `dart pub deps --json` and keeps the root package and its
/// run-time dependencies. Dev dependencies, and packages only they need,
/// are dropped.
///
/// [hashes] and [hostedUrls] come from [parseLockfile]. [licenses] maps
/// package names to SPDX IDs (see [detectLicense]).
DartGraph parsePubDeps(
  String text, {
  required SdkInfo sdk,
  Map<String, String> hashes = const {},
  Map<String, String> hostedUrls = const {},
  Map<String, String?> licenses = const {},
}) {
  // `flutter pub deps` can print lines before the JSON.
  final start = text.indexOf('{');
  if (start < 0) throw const FormatException('No JSON in pub deps output');
  final json = jsonDecode(text.substring(start)) as Map<String, Object?>;
  final rootName = json['root'] as String;
  final all = <String, Map<String, Object?>>{
    for (final p in json['packages'] as List<Object?>)
      (p as Map<String, Object?>)['name'] as String: p,
  };
  final rootJson = all[rootName];
  if (rootJson == null) {
    throw FormatException('Root package $rootName is missing');
  }

  List<String> strings(Object? list) => [
    for (final s in (list as List<Object?>? ?? const [])) s as String,
  ];

  DartPackage make(Map<String, Object?> p, List<String> deps) {
    final name = p['name'] as String;
    final source = p['source'] as String;
    return DartPackage(
      name: name,
      version: source == 'sdk' ? sdk.flutterVersion : p['version'] as String,
      source: source,
      dependencies: deps,
      sha256: hashes[name],
      hostedUrl: hostedUrls[name],
      license: licenses[name],
    );
  }

  final rootDeps = strings(rootJson['directDependencies']);
  final root = make(rootJson, rootDeps);

  final packages = <String, DartPackage>{};
  final queue = [...rootDeps];
  while (queue.isNotEmpty) {
    final name = queue.removeLast();
    if (packages.containsKey(name) || name == rootName) continue;
    final p = all[name];
    if (p == null) throw FormatException('Package $name is missing');
    final deps = strings(p['dependencies']);
    packages[name] = make(p, deps);
    queue.addAll(deps);
  }
  return DartGraph(root, packages);
}

/// Reads the `sha256` and `url` of every hosted package in `pubspec.lock`.
///
/// The lockfile is YAML, but pub always writes it in the same shape, so a
/// line reader is enough and avoids a YAML dependency.
({Map<String, String> hashes, Map<String, String> hostedUrls}) parseLockfile(
  String text,
) {
  final hashes = <String, String>{};
  final urls = <String, String>{};
  String? current;
  final package = RegExp(r'^  ([a-z0-9_]+):\s*$');
  final field = RegExp(r'^      (sha256|url):\s*"?([^"\s]+)"?\s*$');
  for (final line in const LineSplitter().convert(text)) {
    final p = package.firstMatch(line);
    if (p != null) {
      current = p.group(1);
      continue;
    }
    if (line.isNotEmpty && !line.startsWith('    ')) current = null;
    final f = field.firstMatch(line);
    if (f == null || current == null) continue;
    final value = f.group(2)!;
    if (f.group(1) == 'sha256') {
      if (RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) hashes[current] = value;
    } else {
      urls[current] = value;
    }
  }
  return (hashes: hashes, hostedUrls: urls);
}

/// Works out the SPDX ID of a licence from its text, for the licences seen
/// in Dart packages. Returns null when the text matches none, or more than
/// one, so nothing is guessed.
String? detectLicense(String text) {
  // Licence files that bundle many licences (like the Flutter engine's) are
  // long; leave those to a person.
  if (text.length > 20000) return null;
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final found = <String>{
    if (t.contains('Apache License') && t.contains('Version 2.0')) 'Apache-2.0',
    if (t.contains('Mozilla Public License') && t.contains('2.0')) 'MPL-2.0',
    if (t.contains('Permission is hereby granted, free of charge') &&
        t.contains('THE SOFTWARE IS PROVIDED "AS IS"'))
      'MIT',
    if (t.contains('Redistribution and use in source and binary forms'))
      t.contains('Neither the name') ? 'BSD-3-Clause' : 'BSD-2-Clause',
  };
  return found.length == 1 ? found.single : null;
}

/// An Android library (a Maven artifact).
class MavenArtifact {
  const MavenArtifact(this.group, this.artifact, this.version);

  final String group;
  final String artifact;
  final String version;

  String get purl => 'pkg:maven/$group/$artifact@$version';

  @override
  bool operator ==(Object other) =>
      other is MavenArtifact &&
      other.group == group &&
      other.artifact == artifact &&
      other.version == version;

  @override
  int get hashCode => Object.hash(group, artifact, version);

  @override
  String toString() => '$group:$artifact:$version';
}

/// The Android libraries in the app, from Gradle's dependency tree.
class GradleGraph {
  GradleGraph(this.artifacts, this.topLevel, this.edges);

  final Set<MavenArtifact> artifacts;

  /// What the app module itself depends on: Maven artifacts (as purls) and
  /// plugin projects (as `project:<name>`).
  final Set<String> topLevel;

  /// From a purl or `project:<name>` to what it depends on.
  final Map<String, Set<String>> edges;
}

/// Reads the tree printed by
/// `./gradlew :app:dependencies --configuration releaseRuntimeClasspath`.
///
/// Lines look like `|    +--- group:artifact:1.0 -> 1.2 (*)`. Versions
/// after `->` are the ones Gradle picked. Constraint lines `(c)` and
/// unresolved ones `(n)` are skipped.
GradleGraph parseGradleTree(String text) {
  final artifacts = <MavenArtifact>{};
  final topLevel = <String>{};
  final edges = <String, Set<String>>{};
  // Parents of the current line, by depth.
  final stack = <String?>[];
  final line = RegExp(r'^([| ]*)[+\\]--- (.*)$');
  for (final raw in const LineSplitter().convert(text)) {
    final m = line.firstMatch(raw);
    if (m == null) continue;
    final depth = m.group(1)!.length ~/ 5;
    var spec = m.group(2)!.trim();
    String? node;
    if (spec.endsWith(' (c)') || spec.endsWith(' (n)')) {
      node = null;
    } else {
      spec = spec.replaceFirst(RegExp(r' \(\*\)$'), '');
      if (spec.startsWith('project ')) {
        final name = spec.substring('project '.length).split(' ').first;
        node = 'project:${name.replaceFirst(RegExp('^:'), '')}';
      } else {
        node = _parseCoordinate(spec, artifacts);
      }
    }
    if (stack.length > depth) stack.removeRange(depth, stack.length);
    while (stack.length < depth) {
      stack.add(null);
    }
    if (node != null) {
      if (depth == 0) {
        topLevel.add(node);
      } else {
        final parent = stack[depth - 1];
        if (parent != null) (edges[parent] ??= {}).add(node);
      }
    }
    stack.add(node);
  }
  return GradleGraph(artifacts, topLevel, edges);
}

String? _parseCoordinate(String spec, Set<MavenArtifact> artifacts) {
  var coordinate = spec;
  String? resolved;
  final arrow = spec.indexOf(' -> ');
  if (arrow >= 0) {
    coordinate = spec.substring(0, arrow);
    resolved = spec.substring(arrow + 4).split(' ').first;
  }
  final parts = coordinate.split(':');
  if (parts.length < 2) return null;
  final version = resolved ?? (parts.length > 2 ? parts[2] : null);
  if (version == null || version.isEmpty || version.contains('{')) {
    return null;
  }
  final artifact = MavenArtifact(parts[0], parts[1], version);
  artifacts.add(artifact);
  return artifact.purl;
}

/// Everything the SBOM is made from.
class SbomInput {
  SbomInput({
    required this.dart,
    required this.sdk,
    required this.repositoryUrl,
    required this.timestamp,
    this.ref,
    this.commit,
    this.gradle,
    this.rootLicense,
    this.platform,
    this.releaseFiles = const [],
    this.nativePlugins = const {},
    this.nativePackages = const [],
  });

  final DartGraph dart;
  final SdkInfo sdk;

  /// Such as `https://github.com/RajasJoshi/worthly`.
  final String repositoryUrl;
  final DateTime timestamp;

  /// The git tag being released, such as `v1.0.2`.
  final String? ref;
  final String? commit;
  final GradleGraph? gradle;
  final String? rootLicense;

  /// The platform this SBOM is for (one of [releasePlatforms]), or null for
  /// one that covers the Dart packages of every platform.
  final String? platform;

  /// The files attached to the release for [platform].
  final List<ReleaseFile> releaseFiles;

  /// Flutter plugins that build native code on [platform].
  final Set<String> nativePlugins;

  /// Pods and Swift packages of the macOS build.
  final List<NativePackage> nativePackages;

  /// A UUID that only changes when the inputs do, so building the SBOM
  /// twice for the same commit gives the same file.
  String get serial {
    final b = const DartSha256()
        .hashSync(
          utf8.encode(
            [
              ref,
              commit,
              timestamp.toIso8601String(),
              for (final p in dart.packages.values) '${p.name}@${p.version}',
              for (final a in gradle?.artifacts ?? <MavenArtifact>{}) '$a',
              ?platform,
              for (final p in nativePlugins.toList()..sort()) 'native:$p',
              for (final n in nativePackages) n.purl,
              for (final f in releaseFiles) ...[
                '${f.name} ${f.sha256}',
                for (final b in f.contents) '${b.path} ${b.sha256}',
              ],
            ].join('\n'),
          ),
        )
        .bytes
        .sublist(0, 16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}

const _toolName = 'worthly-sbom';
const _toolVersion = '1';
const _flutterRef = 'flutter-sdk';
const _dartRef = 'dart-sdk';

String _rootRef(SbomInput input) => 'app:${input.dart.root.name}';

String _dartRefOf(DartPackage p) =>
    p.isSdk ? 'flutter-sdk:${p.name}' : 'pkg:pub/${p.name}@${p.version}';

String _rootPurl(SbomInput input) {
  final uri = Uri.parse(input.repositoryUrl);
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  final version = input.ref ?? input.commit ?? input.dart.root.version;
  if (uri.host == 'github.com' && segments.length >= 2) {
    return 'pkg:github/${segments[0].toLowerCase()}/'
        '${segments[1].toLowerCase()}@$version';
  }
  return 'pkg:generic/${input.dart.root.name}@$version';
}

String _pubArchive(DartPackage p) =>
    '${p.hostedUrl ?? 'https://pub.dev'}/api/archives/'
    '${p.name}-${p.version}.tar.gz';

String _timestamp(DateTime t) =>
    '${t.toUtc().toIso8601String().split('.').first.replaceAll('Z', '')}Z';

/// Who depends on what, keyed by the bom-refs used in the CycloneDX file.
Map<String, Set<String>> _dependencyMap(SbomInput input) {
  final deps = <String, Set<String>>{};
  final root = _rootRef(input);
  final dart = input.dart;
  deps[root] = {
    for (final d in dart.root.dependencies)
      if (dart.packages[d] case final p?) _dartRefOf(p),
    _flutterRef,
    _dartRef,
    for (final n in input.nativePackages) n.purl,
  };
  for (final n in input.nativePackages) {
    deps[n.purl] = {};
  }
  deps[_flutterRef] = {_dartRef};
  deps[_dartRef] = {};
  for (final p in dart.packages.values) {
    deps[_dartRefOf(p)] = {
      for (final d in p.dependencies)
        if (dart.packages[d] case final q?) _dartRefOf(q),
    };
  }
  final gradle = input.gradle;
  if (gradle != null) {
    // Gradle names Flutter plugins by their pub package name.
    String? refOf(String node) {
      if (node.startsWith('project:')) {
        final p = dart.packages[node.substring('project:'.length)];
        return p == null ? null : _dartRefOf(p);
      }
      return node;
    }

    for (final a in gradle.artifacts) {
      deps[a.purl] ??= {};
    }
    for (final top in gradle.topLevel) {
      final ref = refOf(top);
      if (ref != null && ref != root) deps[root]!.add(ref);
    }
    for (final MapEntry(:key, :value) in gradle.edges.entries) {
      final from = refOf(key) ?? root;
      for (final to in value) {
        final ref = refOf(to);
        if (ref != null && ref != from) (deps[from] ??= {}).add(ref);
      }
    }
  }
  return deps;
}

/// The bom-ref of what a bundled file is built from, or null if unknown.
String? _ownerRef(SbomInput input, BundledFile file) => switch (file.owner) {
  null => null,
  appOwner => _rootRef(input),
  flutterOwner => _flutterRef,
  final plugin => switch (input.dart.packages[plugin]) {
    final p? => _dartRefOf(p),
    null => null,
  },
};

String _releaseRef(ReleaseFile f) => 'release:${f.name}';

String _bundledRef(ReleaseFile f, BundledFile b) => 'file:${f.name}/${b.path}';

String _platformName(String platform) => switch (platform) {
  'android' => 'Android',
  'linux' => 'Linux',
  'windows' => 'Windows',
  'macos' => 'macOS',
  _ => platform,
};

/// One sentence on what the SBOM lists.
String _scope(SbomInput input) {
  final files = input.releaseFiles.map((f) => f.name).join(' and ');
  final parts = [
    'Dart packages used at run time on any platform',
    'the Flutter and Dart SDKs',
    if (input.gradle != null) 'Android libraries from Gradle',
    if (input.nativePackages.isNotEmpty) 'pods and Swift packages',
    if (input.releaseFiles.isNotEmpty)
      'the files with code in $files, with their SHA-256',
  ];
  final listed = switch (parts) {
    [final only] => only,
    [final a, final b] => '$a and $b',
    _ => '${parts.sublist(0, parts.length - 1).join(', ')}, and ${parts.last}',
  };
  final platform = input.platform;
  final intro = platform == null
      ? 'Lists'
      : 'For the ${_platformName(platform)} release. Lists';
  final android =
      (platform == null || platform == 'android') && input.gradle == null
      ? ' Android libraries are not listed.'
      : '';
  return '$intro $listed.$android';
}

/// One sentence on what the SBOM leaves out.
String _notListed(SbomInput input) => switch (input.platform) {
  null =>
    'Libraries built into the Flutter engine, and native libraries of '
        'plugins on Windows, Linux and macOS.',
  'android' =>
    'Libraries built into the Flutter engine, and Android system '
        'libraries.',
  'linux' =>
    'Libraries built into the Flutter engine, and the system libraries '
        'the app loads from the computer, such as GTK and GLib.',
  'windows' =>
    'Libraries built into the Flutter engine, and the Windows system '
        'libraries and Microsoft Visual C++ runtime the app loads from the '
        'computer.',
  'macos' =>
    'Libraries built into the Flutter engine, and macOS system '
        'frameworks.',
  final other => 'Libraries built into the Flutter engine ($other).',
};

/// The SBOM in CycloneDX 1.6 JSON.
Map<String, Object?> toCycloneDx(SbomInput input) {
  final dart = input.dart;
  final sdk = input.sdk;
  final sortedPackages = dart.packages.values.toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  final artifacts = (input.gradle?.artifacts.toList() ?? <MavenArtifact>[])
    ..sort((a, b) => a.purl.compareTo(b.purl));

  List<Map<String, Object?>> licenses(String? id) => [
    if (id != null)
      {
        'license': {'id': id},
      },
  ];

  final components = <Map<String, Object?>>[
    {
      'type': 'framework',
      'bom-ref': _flutterRef,
      'name': 'flutter-sdk',
      'version': sdk.flutterVersion,
      'description': 'Flutter SDK and engine, compiled into the app',
      'licenses': licenses('BSD-3-Clause'),
      'purl': 'pkg:generic/flutter-sdk@${sdk.flutterVersion}',
      'externalReferences': [
        {'type': 'vcs', 'url': 'https://github.com/flutter/flutter'},
      ],
      'properties': [
        if (sdk.frameworkRevision.isNotEmpty)
          {'name': 'flutter:frameworkRevision', 'value': sdk.frameworkRevision},
        if (sdk.engineRevision.isNotEmpty)
          {'name': 'flutter:engineRevision', 'value': sdk.engineRevision},
      ],
    },
    {
      'type': 'framework',
      'bom-ref': _dartRef,
      'name': 'dart-sdk',
      'version': sdk.dartVersion,
      'description': 'Dart runtime, compiled into the app',
      'licenses': licenses('BSD-3-Clause'),
      'purl': 'pkg:generic/dart-sdk@${sdk.dartVersion}',
      'externalReferences': [
        {'type': 'vcs', 'url': 'https://github.com/dart-lang/sdk'},
      ],
    },
    for (final p in sortedPackages)
      {
        'type': 'library',
        'bom-ref': _dartRefOf(p),
        'name': p.name,
        'version': p.version,
        if (p.isSdk)
          'description': 'Part of the Flutter SDK'
        else
          'purl': 'pkg:pub/${p.name}@${p.version}',
        if (p.sha256 case final h?)
          'hashes': [
            {'alg': 'SHA-256', 'content': h},
          ],
        if (p.license case final l?) 'licenses': licenses(l),
        'externalReferences': [
          if (p.source == 'hosted') ...[
            {'type': 'distribution', 'url': _pubArchive(p)},
            {
              'type': 'website',
              'url': 'https://pub.dev/packages/${p.name}/versions/${p.version}',
            },
          ] else if (p.isSdk)
            {'type': 'vcs', 'url': 'https://github.com/flutter/flutter'},
        ],
        if (input.platform case final platform?
            when input.nativePlugins.contains(p.name))
          'properties': [
            {'name': 'worthly:native-code', 'value': platform},
          ],
      },
    for (final a in artifacts)
      {
        'type': 'library',
        'bom-ref': a.purl,
        'group': a.group,
        'name': a.artifact,
        'version': a.version,
        'purl': a.purl,
        'properties': [
          {'name': 'worthly:platform', 'value': 'android'},
        ],
      },
    for (final n in input.nativePackages)
      {
        'type': 'library',
        'bom-ref': n.purl,
        'name': n.name,
        'version': n.version,
        'purl': n.purl,
        if (n.source case final s?)
          'externalReferences': [
            {'type': 'vcs', 'url': s},
          ],
        'properties': [
          if (input.platform case final platform?)
            {'name': 'worthly:platform', 'value': platform},
          {'name': 'worthly:package-manager', 'value': n.manager},
          if (n.checksum case final c?)
            {'name': 'cocoapods:spec-checksum', 'value': c},
        ],
      },
    for (final f in input.releaseFiles)
      {
        'type': 'file',
        'bom-ref': _releaseRef(f),
        'name': f.name,
        'description': 'A file attached to the GitHub release',
        'hashes': [
          {'alg': 'SHA-256', 'content': f.sha256},
        ],
        'properties': [
          if (input.platform case final platform?)
            {'name': 'worthly:platform', 'value': platform},
          {'name': 'worthly:size', 'value': '${f.size}'},
        ],
        'components': [
          for (final b in f.contents)
            {
              'type': 'file',
              'bom-ref': _bundledRef(f, b),
              'name': b.path,
              'hashes': [
                {'alg': 'SHA-256', 'content': b.sha256},
              ],
              'properties': [
                {'name': 'worthly:file-kind', 'value': b.kind},
                {'name': 'worthly:size', 'value': '${b.size}'},
                {
                  'name': 'worthly:built-from',
                  'value': _ownerRef(input, b) ?? 'unknown',
                },
                if (b.ownerGuessed)
                  {
                    'name': 'worthly:built-from-match',
                    'value': 'the plugin name is part of the file name',
                  },
              ],
            },
        ],
      },
  ];
  for (final c in components) {
    // Empty lists are allowed but noisy.
    c.removeWhere((_, v) => v is List && v.isEmpty);
  }

  final deps = _dependencyMap(input);
  final rootRef = _rootRef(input);
  return {
    r'$schema': 'http://cyclonedx.org/schema/bom-1.6.schema.json',
    'bomFormat': 'CycloneDX',
    'specVersion': '1.6',
    'serialNumber': 'urn:uuid:${input.serial}',
    'version': 1,
    'metadata': {
      'timestamp': _timestamp(input.timestamp),
      'lifecycles': [
        {'phase': 'build'},
      ],
      'tools': {
        'components': [
          {
            'type': 'application',
            'name': _toolName,
            'version': _toolVersion,
            'description': 'tool/sbom.dart in the Worthly repository',
          },
        ],
      },
      'component': {
        'type': 'application',
        'bom-ref': rootRef,
        'name': dart.root.name,
        'version': dart.root.version,
        'purl': _rootPurl(input),
        if (input.rootLicense case final l?) 'licenses': licenses(l),
        'externalReferences': [
          {'type': 'vcs', 'url': input.repositoryUrl},
        ],
        if (input.commit != null || input.ref != null)
          'properties': [
            if (input.ref case final r?) {'name': 'git:ref', 'value': r},
            if (input.commit case final c?) {'name': 'git:commit', 'value': c},
          ],
      },
      'properties': [
        if (input.platform case final platform?)
          {'name': 'worthly:platform', 'value': platform},
        {'name': 'worthly:sbom:scope', 'value': _scope(input)},
        {'name': 'worthly:sbom:not-listed', 'value': _notListed(input)},
      ],
    },
    'components': components,
    'dependencies': [
      for (final MapEntry(:key, :value)
          in deps.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
        {'ref': key, 'dependsOn': value.toList()..sort()},
    ],
    'compositions': [
      {
        'aggregate': 'incomplete',
        'assemblies': [rootRef],
      },
    ],
  };
}

/// The SBOM in SPDX 2.3 JSON.
Map<String, Object?> toSpdx(SbomInput input) {
  final dart = input.dart;
  final sdk = input.sdk;
  final ids = <String, String>{};
  final used = <String>{};
  String idFor(String ref) => ids.putIfAbsent(ref, () {
    final base = 'SPDXRef-${ref.replaceAll(RegExp('[^A-Za-z0-9.]+'), '-')}';
    var id = base;
    for (var i = 2; !used.add(id); i++) {
      id = '$base-$i';
    }
    return id;
  });

  final rootRef = _rootRef(input);
  final flutterSource = sdk.frameworkRevision.isEmpty
      ? 'git+https://github.com/flutter/flutter.git'
      : 'git+https://github.com/flutter/flutter.git@${sdk.frameworkRevision}';

  Map<String, Object?> package({
    required String ref,
    required String name,
    required String version,
    required String download,
    required String purpose,
    String? license,
    String? purl,
    String? sha,
    String? comment,
  }) => {
    'SPDXID': idFor(ref),
    'name': name,
    'versionInfo': version,
    'downloadLocation': download,
    'filesAnalyzed': false,
    'licenseConcluded': 'NOASSERTION',
    'licenseDeclared': license ?? 'NOASSERTION',
    'copyrightText': 'NOASSERTION',
    'primaryPackagePurpose': purpose,
    if (sha != null)
      'checksums': [
        {'algorithm': 'SHA256', 'checksumValue': sha},
      ],
    if (purl != null)
      'externalRefs': [
        {
          'referenceCategory': 'PACKAGE-MANAGER',
          'referenceType': 'purl',
          'referenceLocator': purl,
        },
      ],
    'comment': ?comment,
  };

  final sortedPackages = dart.packages.values.toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  final artifacts = (input.gradle?.artifacts.toList() ?? <MavenArtifact>[])
    ..sort((a, b) => a.purl.compareTo(b.purl));
  final version = input.ref ?? dart.root.version;
  String? pluginComment(DartPackage p) {
    final notes = [
      if (p.isSdk) 'Part of the Flutter SDK.',
      if (input.platform case final platform?
          when input.nativePlugins.contains(p.name))
        'Builds native code for ${_platformName(platform)}.',
    ];
    return notes.isEmpty ? null : notes.join(' ');
  }

  String fileComment(ReleaseFile f, BundledFile b) {
    final owner = _ownerRef(input, b) == null
        ? ' What it is built from is not known.'
        : b.ownerGuessed
        ? ' Matched to the plugin whose name is part of the file name.'
        : '';
    return '${b.kind}, ${b.size} bytes, in ${f.name}.$owner';
  }

  final packages = [
    package(
      ref: rootRef,
      name: dart.root.name,
      version: dart.root.version,
      download: input.commit == null
          ? 'git+${input.repositoryUrl}.git'
          : 'git+${input.repositoryUrl}.git@${input.commit}',
      purpose: 'APPLICATION',
      license: input.rootLicense,
      purl: _rootPurl(input),
    ),
    package(
      ref: _flutterRef,
      name: 'flutter-sdk',
      version: sdk.flutterVersion,
      download: flutterSource,
      purpose: 'FRAMEWORK',
      license: 'BSD-3-Clause',
      comment:
          'Flutter SDK and engine, compiled into the app. '
          'Engine revision ${sdk.engineRevision}.',
    ),
    package(
      ref: _dartRef,
      name: 'dart-sdk',
      version: sdk.dartVersion,
      download: 'git+https://github.com/dart-lang/sdk.git@${sdk.dartVersion}',
      purpose: 'FRAMEWORK',
      license: 'BSD-3-Clause',
      purl: 'pkg:generic/dart-sdk@${sdk.dartVersion}',
    ),
    for (final p in sortedPackages)
      package(
        ref: _dartRefOf(p),
        name: p.name,
        version: p.version,
        download: p.source == 'hosted'
            ? _pubArchive(p)
            : p.isSdk
            ? flutterSource
            : 'NOASSERTION',
        purpose: 'LIBRARY',
        license: p.license,
        purl: p.isSdk ? null : 'pkg:pub/${p.name}@${p.version}',
        sha: p.sha256,
        comment: pluginComment(p),
      ),
    for (final a in artifacts)
      package(
        ref: a.purl,
        name: '${a.group}:${a.artifact}',
        version: a.version,
        download: 'NOASSERTION',
        purpose: 'LIBRARY',
        purl: a.purl,
        comment: 'Android library',
      ),
    for (final n in input.nativePackages)
      package(
        ref: n.purl,
        name: n.name,
        version: n.version,
        download: n.source == null ? 'NOASSERTION' : 'git+${n.source}',
        purpose: 'LIBRARY',
        purl: n.purl,
        comment: 'From ${n.manager}',
      ),
    for (final f in input.releaseFiles) ...[
      {
        ...package(
          ref: _releaseRef(f),
          name: f.name,
          version: version,
          download: input.ref == null
              ? 'NOASSERTION'
              : '${input.repositoryUrl}/releases/download/${input.ref}/${f.name}',
          purpose: 'ARCHIVE',
          sha: f.sha256,
          comment: 'A file attached to the GitHub release.',
        ),
        'packageFileName': f.name,
      },
      for (final b in f.contents)
        {
          ...package(
            ref: _bundledRef(f, b),
            name: b.path,
            version: version,
            download: 'NOASSERTION',
            purpose: 'FILE',
            sha: b.sha256,
            comment: fileComment(f, b),
          ),
          'packageFileName': b.path,
        },
    ],
  ];

  final deps = _dependencyMap(input);
  Map<String, Object?> relationship(String from, String type, String to) => {
    'spdxElementId': from,
    'relationshipType': type,
    'relatedSpdxElement': to,
  };
  final relationships = <Map<String, Object?>>[
    relationship('SPDXRef-DOCUMENT', 'DESCRIBES', idFor(rootRef)),
    for (final f in input.releaseFiles) ...[
      relationship('SPDXRef-DOCUMENT', 'DESCRIBES', idFor(_releaseRef(f))),
      for (final b in f.contents) ...[
        relationship(
          idFor(_releaseRef(f)),
          'CONTAINS',
          idFor(_bundledRef(f, b)),
        ),
        if (_ownerRef(input, b) case final owner?)
          relationship(
            idFor(_bundledRef(f, b)),
            'GENERATED_FROM',
            idFor(owner),
          ),
      ],
    ],
    for (final MapEntry(:key, :value)
        in deps.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
      for (final to in value.toList()..sort())
        {
          'spdxElementId': idFor(key),
          'relationshipType': 'DEPENDS_ON',
          'relatedSpdxElement': idFor(to),
        },
  ];

  return {
    'spdxVersion': 'SPDX-2.3',
    'dataLicense': 'CC0-1.0',
    'SPDXID': 'SPDXRef-DOCUMENT',
    'name': [dart.root.name, version, ?input.platform].join('-'),
    'documentNamespace':
        '${input.repositoryUrl}/spdx/${dart.root.name}-$version-${input.serial}',
    'creationInfo': {
      'created': _timestamp(input.timestamp),
      'creators': ['Tool: $_toolName-$_toolVersion'],
      'comment': '${_scope(input)} Not listed: ${_notListed(input)}',
    },
    'packages': packages,
    'relationships': relationships,
  };
}

/// Pretty JSON with a final newline, so the files diff well.
String encodeJson(Map<String, Object?> json) =>
    '${const JsonEncoder.withIndent('  ').convert(json)}\n';
