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
   `key.properties`, release builds fall back to the debug key, which is fine
   for testing and GitHub APKs but not for Play.

For the GitHub workflow, add these repository secrets:
`ANDROID_KEYSTORE_BASE64` (the .jks file, base64-encoded),
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` and `ANDROID_KEY_ALIAS`.
If they are missing, the workflow builds a debug-signed APK.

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
