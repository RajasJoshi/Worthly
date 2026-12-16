# Releasing

## Every release

1. Update `version:` in `pubspec.yaml` (for example `1.1.0+2`; the number
   after `+` must go up with every Play Store upload) and `appVersion` in
   `lib/src/config.dart`. A test checks they match.
2. Move the **Unreleased** notes in `CHANGELOG.md` under a heading for the
   new version.
3. Run `flutter analyze` and `flutter test`.
4. Tag the release, for example `v1.1.0`, and push the tag. The **Release**
   workflow builds Android, Linux, Windows and macOS and attaches the files
   to a draft GitHub release. Check the draft, then publish it.

## SBOM and known vulnerabilities

Each draft release includes an SBOM (software bill of materials), the list
of what the app is built from, in two standard formats:

- `worthly-<tag>-sbom.cdx.json` (CycloneDX 1.6)
- `worthly-<tag>-sbom.spdx.json` (SPDX 2.3)

They list the Flutter and Dart SDKs, every Dart package the app uses at run
time (test-only packages are left out) with the SHA-256 of each package
archive from `pubspec.lock` and its licence, and the Android libraries that
plugins pull in, taken from Gradle. Libraries built into the Flutter engine,
and native libraries of plugins on Windows, Linux and macOS, are not listed;
the files say so. Both files are covered by `SHA256SUMS.txt`.

To write them locally: `flutter pub get`, then `dart run tool/sbom.dart`
(files go to `build/sbom/`). The options are described at the top of
`tool/sbom.dart`.

Before the draft release is made, the workflow checks the SBOM with
[osv-scanner](https://google.github.io/osv-scanner/) against the OSV
vulnerability database, and stops if anything matches. Usually the fix is
to update that package (`flutter pub upgrade <name>`) and tag again. If a
finding does not affect Worthly, record that in `osv-scanner.toml` at the
top of the repository, with a reason and an end date so it is looked at
again:

```toml
[[IgnoredVulns]]
id = "GHSA-xxxx-xxxx-xxxx"
ignoreUntil = 2027-03-31
reason = "Only affects the server side of the package, which Worthly does not use."
```

The **Dependency check** workflow uses the same file. It checks every
package in `pubspec.lock`, test-only ones included, on each pull request
and every Monday.

## Before the first public release

- **Repository links.** `sourceCodeUrl` and `reportProblemUrl` in
  `lib/src/config.dart` point to `https://github.com/RajasJoshi/worthly`
  and its issues page. Change them if the repository lives elsewhere.
- **App ID.** The ID is `io.github.rajasjoshi.worthly`. App stores treat
  the ID as permanent, so keep it once the app is published. It appears in
  `android/app/build.gradle.kts` (`namespace` and `applicationId`), the
  Kotlin folder `android/app/src/main/kotlin/io/github/rajasjoshi/worthly/`,
  `linux/CMakeLists.txt` (`APPLICATION_ID`), the `linux/packaging/` file
  names and `macos/Runner/Configs/AppInfo.xcconfig`
  (`PRODUCT_BUNDLE_IDENTIFIER`).

## Android signing

Google Play needs builds signed with your own upload key.

1. Create a key (keep it and its passwords safe; if lost, Play has a reset
   process, other stores may not):

   ```sh
   keytool -genkey -v -keystore ~/worthly-upload.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Create `android/key.properties` (it is in `.gitignore`):

   ```properties
   storePassword=…
   keyPassword=…
   keyAlias=upload
   storeFile=/home/you/worthly-upload.jks
   ```

3. `flutter build appbundle --release` now signs with that key. Without
   `key.properties`, a local release build falls back to the debug key,
   which is only for testing on your own device.

For the GitHub workflow, add these repository secrets:
`ANDROID_KEYSTORE_BASE64` (the .jks file, base64-encoded),
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` and `ANDROID_KEY_ALIAS`.
If any of them is missing, the Release workflow stops with an error that
names it, instead of building with the debug key. After building, it checks
that the APK and the AAB are signed with the upload key's certificate and
no other, and stops if not.

## Google Play

- Upload the `.aab` from `build/app/outputs/bundle/release/`.
- Store text, data-safety answers and graphics are in
  [STORE_LISTING.md](STORE_LISTING.md). The privacy policy is
  [PRIVACY.md](../PRIVACY.md); Play needs it at a public URL, such as the
  file's page on GitHub or a GitHub Pages site.
- The target API level comes from Flutter (`flutter.targetSdkVersion`).
  Play raises its minimum every year; update Flutter before each release.

## F-Droid

The app has no proprietary dependencies, trackers or ads, so it should fit
F-Droid's inclusion policy. F-Droid builds from source; follow
https://f-droid.org/docs/Submitting_to_F-Droid_Quick_Start_Guide/.

## macOS and Windows stores

- **Mac App Store:** needs an Apple Developer account, a bundle ID you own,
  signing in Xcode and App Store Connect. The app is already sandboxed with
  only network-client and user-selected-file access.
- **Microsoft Store:** package with MSIX (for example the `msix` Dart
  package) and submit through Partner Center.
- **Linux:** the release workflow makes a `.tar.gz`. A Flathub package can
  use `linux/packaging/` (desktop file and icon).
