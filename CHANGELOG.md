# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Each item has a type, such as cash and bank, stocks and funds, bonds,
  retirement, property or a mortgage. A debt type replaces the "I owe this"
  tick box.
- Optional account types from India, the UK, the US, Canada and Australia,
  such as fixed deposits, mutual funds, PPF, EPF, NPS, Cash and Stocks and
  Shares ISAs, SIPPs, 401(k)s, IRAs, TFSAs and superannuation. Each counts as
  one broad type in the totals.
- Breakdown shows totals by type, as shares of what you own and of what you
  owe, with each type split by account type.
- Spreadsheet import reads optional Type and Account type columns, using
  common names such as FD, PPF, Cash ISA, 401(k) or Home loan.
- Export to Excel (.xlsx) from Settings > Your data, with real dates and
  numbers, a bold frozen header and the same columns as the CSV export.

### Changed

- CSV export has two new columns, Type and Account type, after Item.

### Fixed

- An item name starting with =, +, - or @ is written to CSV with a leading
  apostrophe so spreadsheets don't run it as a formula. Importing that CSV
  now removes the apostrophe again, so an exported CSV or Excel file imports
  back unchanged.
- CSV export keeps every digit of an amount instead of rounding to six
  decimals.
- Saving a backup or an export now says so when the file can't be written,
  instead of failing without a message.

### Compatibility

- Data and backup files from 1.0 open as before, with every item as "Other
  assets" or "Other debts". Files saved by this version still open in 1.0,
  which ignores the types. If you edit and save them again in 1.0, the
  types are dropped and those items come back as "Other assets" or "Other
  debts".

### Development

- Stricter static analysis: strict casts, inference and raw types, and
  extra lint rules. Unawaited futures are errors. CI fails on any analyzer
  finding.
- CI checks the workflows with actionlint and zizmor. Every action is pinned
  to a commit SHA, checkouts no longer keep the token, and in the Release
  workflow only the job that makes the draft release can write to the
  repository.
- CI and release builds use exactly the versions in `pubspec.lock`.
- Dependabot waits 7 days before proposing a new version.

## 1.0.1

- Android builds are now signed with the project's own key. If you installed
  the 1.0.0 APK, save a backup file in Settings, uninstall the app, install
  1.0.1 and restore the backup. This is needed only once.