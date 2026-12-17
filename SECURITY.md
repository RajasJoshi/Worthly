# Security policy

## Supported versions

Security fixes are made for the latest release.

## Reporting a problem

Please do **not** open a public issue for a security problem. Use the
repository's private vulnerability reporting instead (on GitHub:
**Security → Report a vulnerability**). Include what you found, how to
reproduce it and which version and platform you used.

You should hear back within a week. Once a fix is released, the report can
be made public, with credit if you want it.

## What the project checks

- From 1.3.0, every file on a release has a signed build provenance
  attestation from the Release workflow, and each platform's downloads are
  linked to their SBOM the same way. You can check a download with
  `gh attestation verify`; see [Checking a download](README.md#checking-a-download).
- Every release includes an SBOM (CycloneDX and SPDX) for each platform,
  the list of what that download is built from, so you can check it against
  your own vulnerability feeds. See [docs/RELEASING.md](docs/RELEASING.md).
- Dependencies are checked against the [OSV](https://osv.dev) database on
  every pull request, weekly, and before each release.
- The file parsers (CSV and .xlsx import, backups, saved data) are fuzz
  tested on every change and more deeply each week.

## Scope

Things we especially want to hear about:

- Ways to read a password-protected backup without its password
- Data being sent anywhere other than the exchange-rate request described in
  [PRIVACY.md](PRIVACY.md)
- Ways around the app lock on a locked device
- Files (backups or spreadsheets) that crash the app or corrupt saved data
