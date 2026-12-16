# Privacy policy

_Last updated: 14 December 2026_

Worthly is a free, open-source app. This policy covers the app on all
platforms (Android, Windows, macOS and Linux).

## What the app collects

Nothing. There is no account, no analytics, no advertising and no crash
reporting. The developers cannot see your data.

## What stays on your device

Everything you enter (items, values, currencies and dates) and your
settings are saved in one file in the app's private storage on your device.
Uninstalling the app deletes it. On Android, the app opts out of Android's
automatic cloud backup, so this file is not copied to Google's servers.

The file is not encrypted, so anyone who can sign in to your device as you
can read it. On Linux and macOS the app makes its folder and files readable
only by your own user account. Restoring a backup first keeps a copy of the
data it replaces in the same folder; the five newest copies are kept.

## The one network request

To convert currencies, the app asks [Frankfurter](https://frankfurter.dev)
for the exchange rates of a date. The request contains only that date and
your home currency's code (for example `2026-12-01` and `INR`). It contains
none of your amounts or item names. Frankfurter, like any web server, can
see the IP address the request comes from. See Frankfurter's own site for
how it handles requests.

You can type rates yourself instead, and the app works without a network
connection.

## Files you save

Backup and CSV files are written only where you choose. If you upload them
to a cloud service, that service's privacy policy applies. Password-protected
backups are encrypted on your device before they are written.

## Permissions (Android)

- **Internet:** to fetch exchange rates.
- **Biometric:** only if you turn on "Lock the app", to unlock with your
  fingerprint, face or device PIN. The app never receives your biometric data.

## Children

The app is not directed at children and collects no data from anyone.

## Changes

Changes to this policy are published with the app's source code and noted
in the changelog.

## Contact

Open an issue at <https://github.com/RajasJoshi/worthly/issues>.
