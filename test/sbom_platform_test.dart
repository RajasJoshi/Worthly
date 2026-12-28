// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/src/sbom.dart';

// Shaped like the `.flutter-plugins-dependencies` file `flutter pub get`
// writes. path_provider_linux has only Dart code; mocktail_plugin is a
// made-up test-only plugin.
const _plugins = '''
{"info": "This is a generated file; do not edit or check into version control.",
 "plugins": {
  "linux": [
   {"name": "jni", "path": "/p/jni/", "native_build": true,
    "dependencies": [], "dev_dependency": false},
   {"name": "path_provider_linux", "path": "/p/ppl/", "native_build": false,
    "dependencies": [], "dev_dependency": false},
   {"name": "url_launcher_linux", "path": "/p/ull/", "native_build": true,
    "dependencies": [], "dev_dependency": false},
   {"name": "mocktail_plugin", "path": "/p/m/", "native_build": true,
    "dependencies": [], "dev_dependency": true}
  ],
  "windows": [
   {"name": "url_launcher_windows", "path": "/p/ulw/", "native_build": true,
    "dependencies": [], "dev_dependency": false}
  ]
 },
 "swift_package_manager_enabled": {"ios": false, "macos": false}}
''';

final _elf = Uint8List.fromList([0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0]);
final _pe = Uint8List.fromList([0x4d, 0x5a, 0x90, 0, 3, 0, 0, 0]);
final _machO = Uint8List.fromList([0xcf, 0xfa, 0xed, 0xfe, 7, 0, 0, 1]);
final _fat = Uint8List.fromList([0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 2]);
final _dex = Uint8List.fromList([0x64, 0x65, 0x78, 0x0a, 0x30, 0x33, 0x35, 0]);
final _png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0]);

// Archive entries get a fixed time, because ArchiveFile stamps each one with
// the current second, and two builds a second apart would differ.
const _fixedTime = 1767225600; // 2026-01-01 00:00 UTC, in seconds.

Uint8List _zip(Map<String, Uint8List> files, {Map<String, String>? links}) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.add(ArchiveFile.bytes(key, value)..lastModTime = _fixedTime);
  }
  for (final MapEntry(:key, :value) in (links ?? const {}).entries) {
    archive.add(ArchiveFile.symlink(key, value)..lastModTime = _fixedTime);
  }
  return ZipEncoder().encodeBytes(archive);
}

Uint8List _tarGz(Map<String, Uint8List> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.add(ArchiveFile.bytes(key, value)..lastModTime = _fixedTime);
  }
  return GZipEncoder().encodeBytes(TarEncoder().encodeBytes(archive));
}

const _sdk = SdkInfo(
  flutterVersion: '3.50.3',
  frameworkRevision: 'abc123',
  engineRevision: 'def456',
  dartVersion: '3.14.3',
);

DartGraph _dart() => parsePubDeps('''
{"root": "worthly", "packages": [
 {"name": "worthly", "version": "1.2.0+4", "kind": "root", "source": "root",
  "dependencies": ["flutter", "jni", "url_launcher_linux"],
  "directDependencies": ["flutter", "jni", "url_launcher_linux"]},
 {"name": "flutter", "version": "0.0.0", "kind": "direct", "source": "sdk",
  "dependencies": []},
 {"name": "jni", "version": "0.15.2", "kind": "direct", "source": "hosted",
  "dependencies": []},
 {"name": "url_launcher_linux", "version": "3.2.2", "kind": "direct",
  "source": "hosted", "dependencies": []}
]}''', sdk: _sdk);

SbomInput _linuxInput({List<NativePackage> nativePackages = const []}) {
  final plugins = parseNativePlugins(_plugins, 'linux');
  final release = readReleaseFile(
    'worthly-v1.2.0-linux-x64.tar.gz',
    _tarGz({
      'bundle/worthly': _elf,
      'bundle/lib/libapp.so': _elf,
      'bundle/lib/libflutter_linux_gtk.so': _elf,
      'bundle/lib/liburl_launcher_linux_plugin.so': _elf,
      'bundle/lib/libdartjni.so': _elf,
      'bundle/lib/libmystery.so': _elf,
      'bundle/data/icudtl.dat': Uint8List.fromList([1, 2, 3]),
      'bundle/data/flutter_assets/assets/icon/app_icon.png': _png,
    }),
    platform: 'linux',
    nativePlugins: plugins,
  );
  return SbomInput(
    dart: _dart(),
    sdk: _sdk,
    ref: 'v1.2.0',
    commit: 'c0ffee',
    repositoryUrl: 'https://github.com/RajasJoshi/worthly',
    timestamp: DateTime.utc(2026, 12, 16, 10),
    rootLicense: 'Apache-2.0',
    platform: 'linux',
    releaseFiles: [release],
    nativePlugins: plugins,
    nativePackages: nativePackages,
  );
}

const _podfileLock = '''
PODS:
  - file_picker_darwin (0.0.1):
    - FlutterMacOS
  - FlutterMacOS (1.0.0)
  - "GoogleUtilities/Environment (8.1.0)":
    - GoogleUtilities/Privacy
  - "GoogleUtilities/Privacy (8.1.0)"
  - SwiftyJSON (5.0.2)

DEPENDENCIES:
  - file_picker_darwin (from `Flutter/ephemeral/.symlinks/plugins/file_picker_darwin/darwin`)
  - FlutterMacOS (from `Flutter/ephemeral`)
  - SwiftyJSON (from `https://github.com/SwiftyJSON/SwiftyJSON.git`, tag `5.0.2`)

SPEC REPOS:
  trunk:
    - GoogleUtilities

EXTERNAL SOURCES:
  file_picker_darwin:
    :path: Flutter/ephemeral/.symlinks/plugins/file_picker_darwin/darwin
  FlutterMacOS:
    :path: Flutter/ephemeral
  SwiftyJSON:
    :git: https://github.com/SwiftyJSON/SwiftyJSON.git
    :tag: 5.0.2

SPEC CHECKSUMS:
  file_picker_darwin: 1111111111111111111111111111111111111111
  FlutterMacOS: 2222222222222222222222222222222222222222
  GoogleUtilities: 3333333333333333333333333333333333333333
  SwiftyJSON: 4444444444444444444444444444444444444444

PODFILE CHECKSUM: 5555555555555555555555555555555555555555

COCOAPODS: 1.16.2
''';

void main() {
  group('plugins', () {
    test('keeps plugins that build native code, not test-only ones', () {
      expect(parseNativePlugins(_plugins, 'linux'), {
        'jni',
        'url_launcher_linux',
      });
      expect(parseNativePlugins(_plugins, 'windows'), {'url_launcher_windows'});
      expect(parseNativePlugins(_plugins, 'android'), isEmpty);
    });
  });

  group('what a file is built from', () {
    (String?, bool) owner(String path, String platform, Set<String> plugins) =>
        ownerOfBundledFile(path, platform: platform, nativePlugins: plugins);

    test('Linux', () {
      const p = {'url_launcher_linux', 'jni'};
      expect(owner('bundle/worthly', 'linux', p), ('app', false));
      expect(owner('bundle/lib/libapp.so', 'linux', p), ('app', false));
      expect(owner('bundle/lib/libflutter_linux_gtk.so', 'linux', p), (
        'flutter',
        false,
      ));
      expect(owner('bundle/data/icudtl.dat', 'linux', p), ('flutter', false));
      expect(owner('bundle/lib/liburl_launcher_linux_plugin.so', 'linux', p), (
        'url_launcher_linux',
        false,
      ));
      expect(owner('bundle/lib/libdartjni.so', 'linux', p), ('jni', true));
      expect(owner('bundle/lib/libmystery.so', 'linux', p), (null, false));
    });

    test('Windows', () {
      const p = {'url_launcher_windows', 'local_auth_windows'};
      expect(owner('worthly.exe', 'windows', p), ('app', false));
      expect(owner('data/app.so', 'windows', p), ('app', false));
      expect(owner('flutter_windows.dll', 'windows', p), ('flutter', false));
      expect(owner('local_auth_windows_plugin.dll', 'windows', p), (
        'local_auth_windows',
        false,
      ));
    });

    test('macOS', () {
      const p = {'file_picker_darwin', 'url_launcher_macos'};
      const app = 'Worthly.app/Contents';
      expect(owner('$app/MacOS/Worthly', 'macos', p), ('app', false));
      expect(
        owner('$app/Frameworks/App.framework/Versions/A/App', 'macos', p),
        ('app', false),
      );
      expect(
        owner(
          '$app/Frameworks/FlutterMacOS.framework/Versions/A/FlutterMacOS',
          'macos',
          p,
        ),
        ('flutter', false),
      );
      expect(
        owner(
          '$app/Frameworks/file_picker_darwin.framework/Versions/A/'
              'file_picker_darwin',
          'macos',
          p,
        ),
        ('file_picker_darwin', false),
      );
    });

    test('Android', () {
      const p = {'jni'};
      expect(owner('lib/arm64-v8a/libapp.so', 'android', p), ('app', false));
      expect(owner('classes2.dex', 'android', p), ('app', false));
      expect(owner('base/lib/x86_64/libflutter.so', 'android', p), (
        'flutter',
        false,
      ));
      expect(owner('lib/arm64-v8a/libdartjni.so', 'android', p), ('jni', true));
    });

    test('two plugins in one file name is not a match', () {
      expect(owner('lib/libab.so', 'linux', {'a', 'b'}), (null, false));
    });
  });

  group('reading release files', () {
    test('lists only files with code, from a tar.gz', () {
      final release = _linuxInput().releaseFiles.single;
      expect(release.contents.map((b) => b.path), [
        'bundle/data/icudtl.dat',
        'bundle/lib/libapp.so',
        'bundle/lib/libdartjni.so',
        'bundle/lib/libflutter_linux_gtk.so',
        'bundle/lib/libmystery.so',
        'bundle/lib/liburl_launcher_linux_plugin.so',
        'bundle/worthly',
      ]);
      final app = release.contents.firstWhere((b) => b.path.endsWith('app.so'));
      expect(app.kind, 'ELF');
      expect(app.size, _elf.length);
      expect(app.sha256, sha256Hex(_elf));
      expect(release.sha256, hasLength(64));
    });

    test('reads a zip and skips links', () {
      const fw = 'Worthly.app/Contents/Frameworks/FlutterMacOS.framework';
      final release = readReleaseFile(
        'worthly-v1.2.0-macos.zip',
        _zip(
          {
            'Worthly.app/Contents/MacOS/Worthly': _fat,
            '$fw/Versions/A/FlutterMacOS': _machO,
            'Worthly.app/Contents/Info.plist': utf8.encode('<plist/>'),
          },
          links: {'$fw/FlutterMacOS': 'Versions/Current/FlutterMacOS'},
        ),
        platform: 'macos',
        nativePlugins: const {},
      );
      expect(
        {for (final b in release.contents) b.path: (b.kind, b.owner)},
        {
          'Worthly.app/Contents/MacOS/Worthly': ('Mach-O', 'app'),
          '$fw/Versions/A/FlutterMacOS': ('Mach-O', 'flutter'),
        },
      );
    });

    test('knows Windows and Android files', () {
      final windows = readReleaseFile(
        'worthly-v1.2.0-windows-x64.zip',
        _zip({
          'worthly.exe': _pe,
          'flutter_windows.dll': _pe,
          'data/app.so': _elf,
          'data/flutter_assets/NOTICES.Z': _png,
        }),
        platform: 'windows',
        nativePlugins: const {},
      );
      expect(windows.contents.map((b) => (b.path, b.kind, b.owner)), [
        ('data/app.so', 'ELF', 'app'),
        ('flutter_windows.dll', 'PE', 'flutter'),
        ('worthly.exe', 'PE', 'app'),
      ]);
      final android = readReleaseFile(
        'worthly-v1.2.0-android.apk',
        _zip({
          'classes.dex': _dex,
          'lib/arm64-v8a/libflutter.so': _elf,
          // A Java class file starts like a fat Mach-O; not code here.
          'META-INF/x.class': _fat,
        }),
        platform: 'android',
        nativePlugins: const {},
      );
      expect(android.contents.map((b) => (b.path, b.kind)), [
        ('classes.dex', 'DEX'),
        ('lib/arm64-v8a/libflutter.so', 'ELF'),
      ]);
    });
  });

  group('native packages', () {
    test('reads pods, leaving out local ones', () {
      final pods = parsePodfileLock(_podfileLock);
      expect(pods.map((p) => p.purl), [
        'pkg:cocoapods/GoogleUtilities@8.1.0',
        'pkg:cocoapods/SwiftyJSON@5.0.2',
      ]);
      expect(pods.first.checksum, '3' * 40);
      expect(pods.last.source, 'https://github.com/SwiftyJSON/SwiftyJSON.git');
    });

    test('reads Swift packages in format 2 and 1', () {
      final v2 = parsePackageResolved('''
{"pins": [
  {"identity": "swift-log", "kind": "remoteSourceControl",
   "location": "https://github.com/apple/swift-log.git",
   "state": {"revision": "abc", "version": "1.6.1"}},
  {"identity": "local", "kind": "localSourceControl",
   "location": "/Users/me/local", "state": {"revision": "def"}}
], "version": 2}''');
      expect(v2.map((p) => p.purl), [
        'pkg:swift/github.com/apple/swift-log@1.6.1',
      ]);
      final v1 = parsePackageResolved('''
{"object": {"pins": [
  {"package": "Yams", "repositoryURL": "https://github.com/jpsim/Yams",
   "state": {"branch": null, "revision": "0123", "version": null}}
]}, "version": 1}''');
      expect(v1.single.purl, 'pkg:swift/github.com/jpsim/Yams@0123');
    });
  });

  group('SBOM for one platform', () {
    test('CycloneDX lists the release file and what is in it', () {
      final bom = toCycloneDx(
        _linuxInput(nativePackages: parsePodfileLock(_podfileLock)),
      );
      final components = (bom['components']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final release = components.firstWhere((c) => c['type'] == 'file');
      expect(release['name'], 'worthly-v1.2.0-linux-x64.tar.gz');
      final files = (release['components']! as List<Object?>)
          .cast<Map<String, Object?>>();
      String? builtFrom(String path) {
        final file = files.firstWhere((f) => f['name'] == path);
        final props = (file['properties']! as List<Object?>)
            .cast<Map<String, Object?>>();
        return props.firstWhere(
              (p) => p['name'] == 'worthly:built-from',
            )['value']
            as String?;
      }

      expect(builtFrom('bundle/lib/libapp.so'), 'app:worthly');
      expect(builtFrom('bundle/lib/libflutter_linux_gtk.so'), 'flutter-sdk');
      expect(
        builtFrom('bundle/lib/liburl_launcher_linux_plugin.so'),
        'pkg:pub/url_launcher_linux@3.2.2',
      );
      expect(builtFrom('bundle/lib/libmystery.so'), 'unknown');

      final plugin = components.firstWhere(
        (c) => c['name'] == 'url_launcher_linux',
      );
      expect(plugin['properties'], [
        {'name': 'worthly:native-code', 'value': 'linux'},
      ]);
      final pod = components.firstWhere((c) => c['name'] == 'SwiftyJSON');
      expect(pod['purl'], 'pkg:cocoapods/SwiftyJSON@5.0.2');

      final metadata = bom['metadata']! as Map<String, Object?>;
      final props = {
        for (final p
            in (metadata['properties']! as List<Object?>)
                .cast<Map<String, Object?>>())
          p['name']: p['value'],
      };
      expect(props['worthly:platform'], 'linux');
      expect(props['worthly:sbom:not-listed'], contains('GTK'));
      expect(props['worthly:sbom:scope'], startsWith('For the Linux release.'));

      // Every bom-ref is unique, and the graph only names listed ones.
      final refs = <String>[];
      void collect(List<Object?> list) {
        for (final c in list.cast<Map<String, Object?>>()) {
          refs.add(c['bom-ref']! as String);
          collect(c['components'] as List<Object?>? ?? const []);
        }
      }

      collect(components);
      refs.add('app:worthly');
      expect(refs.toSet(), hasLength(refs.length));
      for (final d
          in (bom['dependencies']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        expect(refs, contains(d['ref']));
        for (final to in d['dependsOn']! as List<Object?>) {
          expect(refs, contains(to));
        }
      }
    });

    test('SPDX links each file to its release file and its source', () {
      final doc = toSpdx(_linuxInput());
      expect(doc['name'], 'worthly-v1.2.0-linux');
      final packages = (doc['packages']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final ids = {for (final p in packages) p['SPDXID']! as String};
      expect(ids, hasLength(packages.length));
      for (final id in ids) {
        expect(id, matches(RegExp(r'^SPDXRef-[A-Za-z0-9.-]+$')));
      }
      final release = packages.firstWhere(
        (p) => p['primaryPackagePurpose'] == 'ARCHIVE',
      );
      expect(release['packageFileName'], 'worthly-v1.2.0-linux-x64.tar.gz');
      expect(
        release['downloadLocation'],
        'https://github.com/RajasJoshi/worthly/releases/download/v1.2.0/'
        'worthly-v1.2.0-linux-x64.tar.gz',
      );
      final relationships = (doc['relationships']! as List<Object?>)
          .cast<Map<String, Object?>>();
      for (final r in relationships) {
        expect({...ids, 'SPDXRef-DOCUMENT'}, contains(r['spdxElementId']));
        expect({...ids, 'SPDXRef-DOCUMENT'}, contains(r['relatedSpdxElement']));
      }
      String idOf(String name) =>
          packages.firstWhere((p) => p['name'] == name)['SPDXID']! as String;
      final plugin = idOf('bundle/lib/liburl_launcher_linux_plugin.so');
      expect(
        relationships,
        contains(
          equals({
            'spdxElementId': release['SPDXID'],
            'relationshipType': 'CONTAINS',
            'relatedSpdxElement': plugin,
          }),
        ),
      );
      expect(
        relationships,
        contains(
          equals({
            'spdxElementId': plugin,
            'relationshipType': 'GENERATED_FROM',
            'relatedSpdxElement': idOf('url_launcher_linux'),
          }),
        ),
      );
      // Nothing claims what the unknown library is built from.
      final mystery = idOf('bundle/lib/libmystery.so');
      expect(
        relationships.where(
          (r) =>
              r['spdxElementId'] == mystery &&
              r['relationshipType'] == 'GENERATED_FROM',
        ),
        isEmpty,
      );
    });

    test('is the same every time for the same release file', () {
      expect(
        encodeJson(toCycloneDx(_linuxInput())),
        encodeJson(toCycloneDx(_linuxInput())),
      );
      expect(
        encodeJson(toSpdx(_linuxInput())),
        encodeJson(toSpdx(_linuxInput())),
      );
    });
  });
}
