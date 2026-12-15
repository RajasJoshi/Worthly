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
///   package's licence file;
/// - when given the output of Gradle's `dependencies` task, the Android
///   libraries (Maven artifacts) that Flutter plugins pull in.
///
/// What is not listed: libraries built into the Flutter engine, and native
/// libraries of plugins on Windows, Linux and macOS. The CycloneDX file says
/// so in its `compositions`.
library;

import 'dart:convert';

import 'package:cryptography/dart.dart' show DartSha256;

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
  };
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
        {
          'name': 'worthly:sbom:scope',
          'value': input.gradle == null
              ? 'Dart packages used at run time, and the Flutter and Dart '
                    'SDKs. Android libraries are not listed.'
              : 'Dart packages used at run time, the Flutter and Dart SDKs, '
                    'and Android libraries from Gradle.',
        },
        {
          'name': 'worthly:sbom:not-listed',
          'value':
              'Libraries built into the Flutter engine, and native '
              'libraries of plugins on Windows, Linux and macOS.',
        },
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
        comment: p.isSdk ? 'Part of the Flutter SDK' : null,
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
  ];

  final deps = _dependencyMap(input);
  final relationships = <Map<String, Object?>>[
    {
      'spdxElementId': 'SPDXRef-DOCUMENT',
      'relationshipType': 'DESCRIBES',
      'relatedSpdxElement': idFor(rootRef),
    },
    for (final MapEntry(:key, :value)
        in deps.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
      for (final to in value.toList()..sort())
        {
          'spdxElementId': idFor(key),
          'relationshipType': 'DEPENDS_ON',
          'relatedSpdxElement': idFor(to),
        },
  ];

  final version = input.ref ?? dart.root.version;
  return {
    'spdxVersion': 'SPDX-2.3',
    'dataLicense': 'CC0-1.0',
    'SPDXID': 'SPDXRef-DOCUMENT',
    'name': '${dart.root.name}-$version',
    'documentNamespace':
        '${input.repositoryUrl}/spdx/${dart.root.name}-$version-${input.serial}',
    'creationInfo': {
      'created': _timestamp(input.timestamp),
      'creators': ['Tool: $_toolName-$_toolVersion'],
      'comment':
          'Lists the Dart packages used at run time, the Flutter and '
          'Dart SDKs${input.gradle == null ? '' : ', and Android libraries '
                    'from Gradle'}. Libraries built into the Flutter engine, and '
          'native libraries of plugins on Windows, Linux and macOS, are not '
          'listed.',
    },
    'packages': packages,
    'relationships': relationships,
  };
}

/// Pretty JSON with a final newline, so the files diff well.
String encodeJson(Map<String, Object?> json) =>
    '${const JsonEncoder.withIndent('  ').convert(json)}\n';
