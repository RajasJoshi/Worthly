# Releasing

## Every release

1. Update `version:` in `pubspec.yaml` (for example `1.1.0+2`; the number
   after `+` must go up with every Play Store upload) and `appVersion` in
   `lib/src/config.dart`. A test checks they match.
2. Move the **Unreleased** notes in `CHANGELOG.md` under a heading for the
   new version, written exactly as `## 1.1.0`. The release notes are taken
   from that section, and the app shows them when it offers the update.
3. Run `flutter analyze` and `flutter test`.
4. Tag the release, for example `v1.1.0`, and push the tag. The tag must
   match `version:` in `pubspec.yaml`, or the workflow stops. The
   **Release** workflow builds Android, Linux, Windows and macOS, signs
   an attestation for each file (see [Build provenance](#build-provenance))
   and attaches the files to a draft GitHub release. Check the draft, then
   publish it. Installed copies see the update only once it is published.

## In-app updates

The copies on the GitHub release check for a newer release when they open
(Settings > App > Check for updates turns it off). The app asks
`https://api.github.com/repos/RajasJoshi/Worthly/releases/latest`, which
skips drafts and pre-releases, and compares the tag with its own version.

- **Android** asks in a pop-up (`UpdateGate` in `update_ui.dart`). On
  Install, a full-screen overlay (`UpdateOverlay`) covers the app while it
  downloads `worthly-<tag>-android.apk` unless it already has it, checks
  its size and its SHA-256 in `SHA256SUMS.txt`, and hands it to Android's
  installer. Android installs it only if it is signed with the same key
  as the installed app. With Settings > App > Download updates on Wi-Fi
  on (the default), the app downloads a new release ahead of time while
  it is open on an unmetered network, and a daily job (`AutoUpdateJob` in
  `AutoUpdates.kt`) does the same while the app is closed, with the
  battery not low, then posts a "ready to install" notification. Neither
  installs.
- The install always goes through Android's standard update dialog
  (`setRequireUserAction(USER_ACTION_REQUIRED)` on Android 12 and later,
  the default before), shown over the overlay. Cancelling it closes the
  overlay; if Android doesn't report how the dialog ended, Close appears
  a few seconds after the app is back in front. After the update, a
  notification says it's done, since Android doesn't let the app reopen
  itself.
- **Windows, macOS and Linux** open the release page; the user downloads
  and replaces the app as before.

The background job is Kotlin and has its own copy of the API address and
the download prefix (`Releases` in `AutoUpdates.kt`). If the repository
moves, change them there as well as in `lib/src/config.dart`.

So the updater keeps working, keep the asset names
`worthly-<tag>-android.apk`, `-linux-x64.tar.gz`, `-windows-x64.zip`,
`-macos.zip` and `SHA256SUMS.txt` that the Release workflow makes. The
checksum catches a broken or cut-off download. It does not protect against
someone who can change the release itself, which is why Android's own
signature check matters: guard the upload key.

The first version with the updater can't install itself, so people on
1.1.0 or earlier update by hand once. Copies of 1.0.0 are signed with the
debug key, so Android refuses the update; the app explains how to back up,
reinstall and restore. Copies of 1.2.0 and 1.3.0 compare download links
with the repository's old lower-case name and so only open the release
page. None of 1.3.0 and earlier has the pop-up, so people on them install
the first version with it by hand.

To try the background download on a test phone, close Worthly and run
the job at once with
`adb shell cmd jobscheduler run -f io.github.rajasjoshi.worthly 41`.

### Builds for app stores

App stores update the app themselves and don't allow it to install its own
updates (Google Play restricts `REQUEST_INSTALL_PACKAGES`). Build for a
store with:

```sh
flutter build appbundle --release --dart-define=WORTHLY_UPDATES=false \
  --android-project-arg=worthly.store=true
```

`WORTHLY_UPDATES=false` removes the check, its setting and the update
notice. `worthly.store=true` merges `android/app/src/store/AndroidManifest.xml`
into the release build, which removes the install permission, the
network state permission, the updater's receiver and the background job.
The Release workflow builds the `.aab` this way, and CI checks that the
permissions, the receiver and the job are in the GitHub build and not in
the store build. Use `--dart-define=WORTHLY_UPDATES=false` for every other store or
package too (F-Droid, Flathub, the Mac App Store, the Microsoft Store).

## SBOM and known vulnerabilities

Each draft release includes an SBOM (software bill of materials), the list
of what the app is built from, for each platform, in two standard formats:

- `worthly-<tag>-<platform>-sbom.cdx.json` (CycloneDX 1.6)
- `worthly-<tag>-<platform>-sbom.spdx.json` (SPDX 2.3)

where `<platform>` is `android`, `linux`, `windows` or `macos`. Each one
lists:

- the Flutter and Dart SDKs, and every Dart package the app uses at run
  time (test-only packages are left out) with the SHA-256 of each package
  archive from `pubspec.lock` and its licence. The Dart packages are the
  same in all four, so each also has the plugin packages that only another
  platform uses;
- which Flutter plugins build native code for that platform;
- the files attached to the release for that platform (the APK and AAB,
  the Linux tar.gz, the Windows zip or the macOS zip) with their SHA-256,
  and inside each, every file with code: executables, libraries, Android
  `.dex` files and the Flutter engine's ICU data, with its SHA-256 and what
  it is built from (the app, the Flutter engine or a plugin);
- on Android, the Android libraries that plugins pull in, taken from
  Gradle; on macOS, any pods or Swift packages the build resolved.

Not listed: libraries built into the Flutter engine (their licences are in
the app's `NOTICES` file, but not their versions), and system libraries the app loads from the device or
computer, such as GTK on Linux or the Visual C++ runtime on Windows. The
files say so. All of them are covered by `SHA256SUMS.txt`.

If the workflow warns that a file in a release doesn't match anything, a
plugin or a build change has added a library the SBOM can't name. The file
is still listed with its SHA-256, as built from `unknown`; check where it
comes from, and if it's a plugin's, add the rule for it to
`ownerOfBundledFile` in `tool/src/bundle.dart`.

To write the SBOM locally: `flutter pub get`, then `dart run tool/sbom.dart`
(files go to `build/sbom/`). For one platform, add `--platform linux` and
`--artifact` with the file to describe. The options are described at the
top of `tool/sbom.dart`.

Before the draft release is made, the workflow checks each platform's SBOM
with [osv-scanner](https://google.github.io/osv-scanner/) against the OSV
vulnerability database, and stops if anything matches. Each platform is a
job of its own, so the run shows every platform's result even when one
fails. osv-scanner checks what has a package URL in an ecosystem OSV
covers: the Dart packages, the Android libraries and Swift packages. OSV
has no database for CocoaPods, the Flutter engine or the files inside the
release, so it skips those (it prints a line for each file); for the
engine, watch Flutter's security advisories on GitHub. Usually the fix is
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

## Build provenance

After the builds and the SBOM checks, the `attest` job in the Release
workflow signs a [build provenance attestation](https://docs.github.com/en/actions/security-guides/using-artifact-attestations-to-establish-provenance-for-builds)
for every file of the release: the APK and AAB, the Linux, Windows and
macOS downloads, the SBOM files and `SHA256SUMS.txt`. It records the
file's SHA-256, this repository, the workflow file, the tag, the commit
and that it ran on a GitHub-hosted runner. It also attests each platform's
downloads with that platform's CycloneDX SBOM, so the SBOM is tied to the
exact files it describes.

The signature comes from [Sigstore](https://www.sigstore.dev/) with a
certificate that lives a few minutes and is issued for this workflow run
only, so there is no signing key to keep. GitHub stores the attestations
with the repository (they show under **Actions → Attestations**), and
Sigstore's public transparency log records each signing.

The `attest` job is the only one that can ask for the signing token
(`id-token: write`) and store attestations (`attestations: write`). It
builds nothing and runs no project code. It also writes `SHA256SUMS.txt`,
so the sums file is attested like the rest. Before the draft is made, it
checks every file with `gh attestation verify`, the same way users are
told to, and the release stops if any check fails.

No repository setting is needed. Artifact attestations work in public
repositories on every GitHub plan; if this repository were made private
on a personal plan, the `attest` job would fail and so would the release.
Tagging the same version again (after deleting a broken draft) signs new
attestations; the old ones stay, which does no harm, since each one only
vouches for a file with its exact SHA-256.

### Checking a download

With the [GitHub CLI](https://cli.github.com), signed in with
`gh auth login`:

```sh
gh attestation verify worthly-v1.3.0-linux-x64.tar.gz \
  --repo RajasJoshi/Worthly \
  --signer-workflow RajasJoshi/Worthly/.github/workflows/release.yml \
  --source-ref refs/tags/v1.3.0
```

`--source-ref` is optional; with it, the check also fails for a file built
from another tag. To see the SBOM attached to a download, add
`--predicate-type https://cyclonedx.org/bom --format json --jq
'.[0].verificationResult.statement.predicate'`.

To check without reaching GitHub each time, save the attestations once
with `gh attestation download <file> --repo RajasJoshi/Worthly`, then pass
the saved `.jsonl` file to `gh attestation verify` with `--bundle`.

Releases before 1.3.0 have no attestations; check those against
`SHA256SUMS.txt` on the release page. The in-app updater doesn't read
attestations: on Android it checks the download against `SHA256SUMS.txt`,
and Android checks the app's signature.

## Before the first public release

- **Repository links.** `sourceCodeUrl` and `reportProblemUrl` in
  `lib/src/config.dart` point to `https://github.com/RajasJoshi/Worthly`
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

- Upload the `.aab` from the GitHub release, or build it as described
  under [Builds for app stores](#builds-for-app-stores). Never upload an
  APK from the GitHub release: it has the in-app updater.
- Store text, data-safety answers and graphics are in
  [STORE_LISTING.md](STORE_LISTING.md). The privacy policy is
  [PRIVACY.md](../PRIVACY.md); Play needs it at a public URL, such as the
  file's page on GitHub or a GitHub Pages site.
- The target API level comes from Flutter (`flutter.targetSdkVersion`).
  Play raises its minimum every year; update Flutter before each release.

## F-Droid

The app has no proprietary dependencies, trackers or ads, so it should fit
F-Droid's inclusion policy. F-Droid builds from source; follow
https://f-droid.org/docs/Submitting_to_F-Droid_Quick_Start_Guide/. Its build
recipe should pass the flags under
[Builds for app stores](#builds-for-app-stores), since F-Droid updates the
app itself.

## macOS and Windows stores

- **Mac App Store:** needs an Apple Developer account, a bundle ID you own,
  signing in Xcode and App Store Connect. The app is already sandboxed with
  only network-client and user-selected-file access.
- **Microsoft Store:** package with MSIX (for example the `msix` Dart
  package) and submit through Partner Center.
- **Linux:** the release workflow makes a `.tar.gz`. A Flathub package can
  use `linux/packaging/` (desktop file and icon).
