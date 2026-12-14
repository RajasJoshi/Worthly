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
  dart format .
  flutter analyze
  flutter test
  ```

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
