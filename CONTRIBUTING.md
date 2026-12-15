# Contributing to Worthly

Thanks for helping. Bug reports, ideas, translations and code are all
welcome.

## Before you start

- For a bug, open an issue with steps to reproduce, your platform and the
  app version (Settings → About).
- For a new feature, open an issue first so we can agree on the approach.
  The app aims to stay small, private and offline-first: features that need
  an account, a server or tracking will not be accepted.

## Setting up

1. Install Flutter 3.50 or later.
2. `flutter pub get`
3. `flutter test` should pass before you change anything.

## Making a change

- Keep pull requests focused on one thing.
- Add or update tests for what you change (`test/`). Logic in `lib/src/`
  should be tested without the UI where possible.
- Run these before opening a pull request; CI runs the same checks:

  ```sh
  dart format lib test tool
  flutter analyze --fatal-infos
  flutter test
  ```

- The analyzer runs with strict casts, strict inference and extra lint
  rules (`analysis_options.yaml`). Fix a finding rather than silencing it;
  if an `// ignore:` is really needed, say why on the same line.
- Tests live in `test/`. Besides plain unit and widget tests there are:
  - **Mock tests** (`test/mocks/`), which use
    [mocktail](https://pub.dev/packages/mocktail) to make storage, the rate
    source, the device or the unlock prompt fail in ways a fake can't.
  - **Fuzz tests** (`test/fuzz/`, tag `fuzz`), which feed the parsers
    thousands of random and mutated inputs and check that they only fail
    with the app's own error types and read back what was written. Every
    `flutter test` runs 200 inputs per target; set `WORTHLY_FUZZ_RUNS` for
    more, and `WORTHLY_FUZZ_SEED` to replay a failure. A weekly workflow runs
    many more with a new seed.
  - Coverage: `flutter test --coverage`, then
    `dart run tool/coverage.dart`. CI fails if line coverage drops below
    75%.

- If you change a workflow in `.github/workflows/`, CI also checks it with
  [actionlint](https://github.com/rhysd/actionlint) and
  [zizmor](https://docs.zizmor.sh). Pin any new action to a full commit
  SHA with its version in a comment, and give each job only the
  permissions it needs.

- Adding or updating a dependency: the **Dependency check** workflow
  checks `pubspec.lock` against the [OSV](https://osv.dev) vulnerability
  database on every pull request and weekly. `dart run tool/sbom.dart`
  writes the SBOM (the list of everything the app is built from) to
  `build/sbom/`; see [docs/RELEASING.md](docs/RELEASING.md).

- Write user-facing text in plain, short sentences, the way the existing
  screens do. Use the true minus sign (−) for negative amounts.
- New source files start with the licence header:

  ```dart
  // Copyright 2026 The Worthly authors.
  // SPDX-License-Identifier: Apache-2.0
  ```

- Add a line under **Unreleased** in `CHANGELOG.md` for anything users
  would notice.

## Data format

The saved file and backups use the format in `lib/src/model.dart`
(`AppData.formatVersion`). If you change it, bump the version, keep reading
older files, and add a test that loads an old file.

## Licence of contributions

By contributing, you agree that your contribution is licensed under the
Apache License, Version 2.0, as described in section 5 of the
[licence](LICENSE).
