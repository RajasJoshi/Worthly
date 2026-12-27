# Privacy policy

_Last updated: 27 December 2026_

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

## Network requests

The app makes three kinds of request. None contains your amounts or item
names, and none identifies you. Like any web server, the servers can see
the IP address a request comes from.

### Exchange rates

To convert currencies, the app asks [Frankfurter](https://frankfurter.dev)
for the exchange rates of a date. The request contains only that date and
your home currency's code (for example `2026-12-01` and `INR`). See
Frankfurter's own site for how it handles requests.

You can type rates yourself instead, and the app works without a network
connection.

### Live prices

Only items you link to a live price are priced this way. A new entry
fetches their prices, unless you turn that off in Settings > Live prices;
**Update prices** fetches them when you tap it.

- **Gold, silver and coins:** the app downloads one file for each
  currency your linked items are in, for the entry's date, from the free
  [exchange-api](https://github.com/fawazahmed0/exchange-api) project
  (through the jsDelivr network, or the project's own mirror on
  Cloudflare Pages if that fails). The request contains only the
  currency and the date (for example `inr` and `2026-12-27`). The file
  holds every metal and coin, so it doesn't say which you hold.
- **Indian mutual funds:** the app downloads AMFI's daily list of every
  scheme's NAV from [amfiindia.com](https://www.amfiindia.com). The
  request is the same for everyone.
- **Shares and ETFs:** only if you add an Alpha Vantage key in Settings.
  For each linked share the app asks
  [Alpha Vantage](https://www.alphavantage.co) for its price, sending the
  share's symbol (for example `TSCO.LON`) and your key. So Alpha Vantage
  can see which shares you look up, but never how many you hold. The key
  stays in a file of its own in the app's folder on this device. It is
  not put in the data file or in backups. Remove it in Settings to stop
  these requests. See Alpha Vantage's own privacy policy.

You can always type prices yourself, and the app works without a network
connection.

### Checking for updates

The copies of Worthly downloaded from GitHub ask GitHub for the latest
release of Worthly when the app opens, and when you come back to it a day
or more after the last check. The request is the same for everyone: it names Worthly's repository,
not you, your device or the version you have, and it carries no cookies.
The app compares the answer with its own version on your device. Nothing
about the check is saved.

On Android, a pop-up asks whether to install a new version. Only when
you tap Install does the app download it from GitHub (unless it already
has), check it against the checksums published with the release and hand
it to Android's installer, which asks you to confirm. To make that quick,
the app also downloads a new version ahead of time on a network that
doesn't cost money, such as Wi-Fi: while it is open, and in a check once
a day while it is closed. These downloads never install anything. Turn
them off in Settings > App > Download updates on Wi-Fi; then nothing is
downloaded until you tap Install.

On Windows, macOS and Linux, Update opens the release page in your
browser instead, and nothing is downloaded.

Turn all of this off in Settings > App > Check for updates. Builds made for app
stores leave the check out entirely, because the store updates the app. See
[GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)
for how GitHub handles requests.

## Reminders

If you turn on a reminder to log your balances, the app works out the
next date on your device. On Android it asks the system to show a
notification at that time. The notification says only how long it has
been since your last entry, never an amount, and nothing is sent over the
network. Turning the reminder off cancels it.

## Files you save

Backup and CSV files are written only where you choose. If you upload them
to a cloud service, that service's privacy policy applies. Password-protected
backups are encrypted on your device before they are written.

Automatic backups, when you turn them on, go only to the folder you pick.
If a cloud drive's app syncs that folder, that service's privacy policy
applies to them. Worthly itself sends them nowhere. With a password, the
key made from it is kept in the app's own folder on this device, so
automatic backups can be locked without asking each time. It is never put
in a backup. Anyone who can read the app's folder can read your data file
there anyway.

## Permissions (Android)

- **Internet:** to fetch exchange rates and live prices and, unless
  turned off, to check GitHub for a new version.
- **Install apps:** only in the copy from GitHub, so it can install its
  own updates. Android asks you to allow this the first time.
- **Network state:** only in the copy from GitHub, so update downloads
  ahead of time happen on Wi-Fi and not on mobile data. The app doesn't read which
  network you use.
- **Notifications:** on Android 13 and later, Android asks you to allow
  them when you choose a reminder in Settings, or tap Allow next to it.
  Until you do, the reminder still shows inside the app. The copy from
  GitHub also uses them to say that an update is ready to install, or
  was installed.
- **Run at startup:** so a reminder you set still comes after the phone
  restarts, and so the daily update check carries on. The app does
  nothing else at startup.
- **Biometric:** only if you turn on "Lock the app", to unlock with your
  fingerprint, face or device PIN. The app never receives your biometric data.

Automatic backups need no storage permission. The folder is one you pick
in Android's own folder picker, which lets Worthly use that folder and no
other, until you pick another one.

## Children

The app is not directed at children and collects no data from anyone.

## Changes

Changes to this policy are published with the app's source code and noted
in the changelog.

## Contact

Open an issue at <https://github.com/RajasJoshi/worthly/issues>.
