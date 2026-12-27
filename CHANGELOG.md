# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## 1.6.0

### Added

- Live prices. An item entered by weight or units can be linked to a
  price with **Use a live price** under its price, and each new entry
  then fills in the day's price; **Update prices** fetches them again,
  and typing a price still works. Gold and silver come by purity (24, 22,
  18, 14 and 9 carat, fine and sterling silver) in any unit, tolas
  included, and sovereign gold bonds are priced per gram. Prices in
  rupees add India's 15% import duty by default, which **Settings → Live
  prices** can change for each currency and metal. Coins such as Bitcoin
  and Ether come from the same source, Indian mutual funds from AMFI's
  daily NAVs, and shares and ETFs from Alpha Vantage with your own free
  key, kept on the device and out of backups. Gold, silver and coin
  requests name only the currency and the date, the AMFI file is the
  same for everyone, and share requests name the symbol; none sends an
  amount. Funds and shares fill only for today's entries. Worthly 1.5
  opens these files and keeps the typed prices.

## 1.5.0

### Added

- Colour themes. Settings has a choice of accent colours (green, teal,
  blue, indigo, purple and slate), and on Android 12 and later Worthly
  can take its colours from the wallpaper, as other apps do with
  Material You. A true black dark mode, for OLED screens, makes the
  backgrounds pure black. Gains stay green and losses red whatever the
  colour, and every theme is checked for readable text. Green is still
  the default. Worthly 1.4 opens these files and shows green.
- Automatic backups and a restore check. Turn on **Back up automatically**
  in Settings and pick a folder, such as one Proton Drive's app syncs;
  after each change Worthly writes that day's backup there, keeps the
  newest 10 days and reads each one back to check it opens and matches
  your data. **Check a backup file** does the same for any backup, without
  changing anything, and backups saved by hand are checked before they
  are saved.

## 1.4.0

### Added

- Amounts entered the way each type is measured. Gold and other metals
  start with a weight, in grams, kilograms, troy ounces or tolas, times
  the price of one unit; crypto starts with a number of coins times a
  price; shares, funds, bonds and retirement accounts can be entered as
  units times a price; and any item can still be entered by value, as
  for digital gold. ISAs, pensions, PPF, 401(k)s and other account types
  are entered by value only. The value is worked out and used for every
  total. A new entry carries the weight or units and the last price
  forward, so only the price needs typing. Pick the way in the item's
  sheet on a phone, or from the menu in the value field on a computer.
  Breakdown shows the weight or units, and spreadsheet export and import
  carry the quantity, unit and price per unit. Worthly 1.3 opens these
  files and reads the values, but drops the weights and units if it
  saves them.
- Updates on Android, for the copy from GitHub. When a new version is
  out, a pop-up asks whether to install it, with what changed. Install
  covers the app with a full-screen overlay that pauses it while the
  update downloads and is checked against the release's checksums; Back
  and taps on the screens underneath do nothing, and the download can be
  cancelled. Then Android's own update dialog asks you to confirm.
  Worthly closes while it installs, and a notification says when it's
  done. Cancelling Android's dialog closes the overlay. Not now asks
  again at the next check.
- Downloading updates ahead of time on Android, so installing is quick:
  on Wi-Fi or another network that doesn't cost money, while the app is
  open, and once a day in the background with the battery not low. A
  notification says when an update is ready. It never installs without
  your yes. Turn it off in Settings > App > Download updates on Wi-Fi.

### Changed

- The copy from GitHub asks for one more Android permission, to see
  whether the network costs money, so downloads ahead wait for Wi-Fi. App
  store builds leave it out.

### Fixed

- Update on Android only opened the release page since the repository was
  renamed to Worthly, because download links with the new capital letter
  were not recognised. Copies of 1.2.0 and 1.3.0 have this problem, so
  install the next version from the release page once.

## 1.3.0

### Added

- A report for each year, from Year by year on the Breakdown screen:
  where net worth started and ended, how it changed (also as a
  percentage, and split into balances and exchange rates), a chart of the
  year and how each type grew. Each year starts where the one before it
  ended, so the years add up; the first starts at your first entry.
- The net worth chart on the Log shows where net worth is heading if its
  trend holds, as a dashed line, with a line under the chart such as "If
  the trend holds: about ₹36,50,000 by 2 Nov 2027". The trend is the
  straight line that best fits the entries in the chart's range (6 months,
  1 year or All), by date, so uneven gaps between entries count properly.
  It goes as far ahead as the entries go back, at most a year, and says
  how many entries over how long it comes from and how much a month it
  adds. It needs 4 entries over 3 months; until then the chart says so.
  Amounts are rounded to three figures, hidden amounts hide it, and screen
  readers read it with the chart.
- A net worth goal: an amount, in any currency, and a date if you like.
  The Log shows how far along you are, how much is left and, with a date,
  about how much to add each month. Set it in Settings or from the Log.
  Hidden amounts hide it too.
- Each entry can record the money added since the entry before: new money
  you put in, such as savings from your pay, or money you took out as a
  negative amount, in any currency. It's optional, and entries without it
  work as before.
- Breakdown shows saving and growth over 6 months, a year or all entries,
  once some entry has money added: how much you saved per month on
  average, how much of the change in net worth was money added and how
  much was growth (markets, interest, fees and exchange rates), and growth
  as a percentage leaving money added out. Worthly doesn't know your
  income, so saving isn't shown as a share of it. When only some changes
  in the range have money added, the section says how many it covers.
- The entry screen shows how much of the change since the previous entry
  was money added and how much was growth.
- The list of entries shows money added with each entry, and spreadsheet
  export adds Money added and Money added currency columns once some entry
  has it. Import reads them back, and you can match them to any column.
- Backups include the goal, the reminder choice and money added.

### Changed

- The reminder to log your balances can now come every week, every month
  or every 3 months after your last entry, or be off. On Android it also
  comes as a notification at 10 AM on the day it is due, even after a
  restart. Android 13 and later need you to allow notifications: choose a
  reminder in Settings, or tap Allow next to it. On Windows, macOS and
  Linux it shows in the app as before. The notification never shows an
  amount.
- For the reminder, the Android app asks for permission to show
  notifications, and starts briefly after the phone restarts or Worthly
  updates, to set the reminder again.
- Files and backups saved by 1.3 still open in Worthly 1.2, which ignores
  the goal and money added and keeps a monthly reminder for any choice but
  off. If 1.2 then saves the file, the goal, the money added and the
  reminder choice are lost.

### Security

- Every file on a GitHub release comes with a signed build provenance
  attestation, which says which repository, workflow, tag and commit built
  it, and each platform's downloads are linked to their SBOM the same way.
  Check a download with `gh attestation verify`, as the README describes.

## 1.2.0

### Added

- Each change in net worth also shows as a percentage of the net worth it
  started from, such as +₹2,39,451 (+8.5%): on the Log, in the list of
  entries and on the entry screen, for the total and for the balances and
  exchange rate parts. No percentage shows when net worth started at zero
  or below, or while amounts are hidden.
- The net worth chart says how much net worth changed over the range it
  shows (6 months, 1 year or All), in amount and percentage.
- On a computer, the entry screen shows each asset's change since the
  previous entry as a percentage under the amount. Debts show the amount
  only.
- Worthly checks GitHub for a new version when it opens, and again when you
  come back to it a day later. When there is one, the Log says so and shows
  what's new. On Android, Update downloads it, checks it against the
  release's checksums and hands it to Android's installer, which asks you
  to confirm. The update window shows the download's progress and can
  cancel it; if you hide the window, the Log shows the progress. On
  Windows, macOS and Linux, Update opens the release page. The check sends
  nothing about you or your data, and Settings > App > Check for updates
  turns it off. Builds for app stores leave it out.
- Copies of 1.1.0 and earlier can't update themselves, so install 1.2.0 by
  hand once. Later versions arrive through the app.
- Breakdown shows growth by type over 6 months, a year or all entries. Each
  type, such as stocks and funds or a mortgage, shows what it did to your
  net worth, with a percentage for what you own, and how much of that came
  from the balances themselves and how much from exchange rates. Tap a type
  to see its chart. A debt counts by what it did to net worth, so paying it
  down shows as a rise. Screen readers read each type as one button, and
  the rows wrap with large text.
- Screen readers read the name of the item with each field and button on
  the entry screen, such as "Value of HDFC PPF" or "Remove HDFC PPF", and
  read hidden amounts as "hidden" instead of a row of dots. A problem when
  saving is read out, and the field to fix gets the focus. Notices on the
  Log are read out when they appear.

### Changed

- On a phone, the entry screen has a number field on each item's row, with
  the number keyboard. Next moves to the following item, and the change
  since the last entry shows under the previous value as you type. Tap the
  name to change the name, currency or type.
- Leaving a new or edited entry with changes asks whether to discard them.
  Keep editing is the default, and an entry with no changes closes as
  before.
- Every screen fits at large text sizes, up to 200%. Fixed widths grow with
  the text, rows put the amount under the name when there is no room
  beside it, and the Log's four cards go two by two when four would be too
  narrow. On a narrow screen with large text, the chart range buttons
  become a menu.
- The Android app asks for permission to install apps, so it can install
  an update you chose to download. Android asks you to allow this the first
  time you update.
- Restoring a backup keeps only the five newest copies of the data it
  replaced, instead of one copy per restore forever.

### Fixed

- Breakdown keeps the capitals in currency names when it says what a 1%
  move in a currency does to your net worth, such as "the US dollar" or
  "the Indian rupee", instead of "the uS dollar" or "the indian rupee".

### Security

- The release workflow stops if any Android signing secret is missing,
  instead of quietly signing the APK and AAB with the debug key. It also
  checks that both files carry the upload key's certificate before the
  release is made.
- Android's recent apps no longer show a picture of Worthly with your
  amounts. On Android 13 and later this is always on, and screenshots still
  work. On Android 12 and earlier it is on while the app lock or "Hide
  amounts on opening" is on, and then screenshots of Worthly are blocked
  too, because Android has no other way to do it there.
- On Linux and macOS, the data file, its temporary file and the copies kept
  before a restore are readable only by your user account, and so is the
  folder they are in. Files written by earlier versions are closed up the
  next time the app opens.
- Each platform's download now has its own SBOM and vulnerability check:
  Android, Linux, Windows and macOS, not only the Dart and Android parts.
  Each SBOM also lists the files with code inside that download (the app,
  the Flutter engine and the plugins' native libraries) with their SHA-256
  and what each is built from. The files are named
  `worthly-<tag>-<platform>-sbom.cdx.json` and `.spdx.json`.

### Development

- The GitHub release notes are this version's section of the changelog.
- The release stops if the tag doesn't match the version in
  `pubspec.yaml`.
- The `.aab` on the release is built for app stores, without the in-app
  updater. CI checks that the install permission is in the GitHub build
  and not in the store build.

## 1.1.0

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
- Saving no longer fails when two changes happen at the same moment, such as
  flipping two settings quickly.
- A number too long to store (hundreds of digits) is no longer accepted as
  an amount, so it can't stop the app from saving.
- CSV import picks the right separator when the first row has commas,
  semicolons or line breaks inside quotes.
- Importing an .xlsx file with a cell far beyond column XFD is refused
  instead of using a huge amount of memory.
- Importing an .xlsx file whose sheet unpacks to more than 20 MB is refused,
  so a small, highly compressed file can't fill memory.
- A damaged or crafted backup can no longer ask for more than ten times the
  usual password work, and a file holding an infinite number is refused.
  Making a backup checks the same limit, so it never writes one that restore
  would refuse.
- Exchange rates out of a number's range are left out instead of being
  saved as zero or infinity.
- Excel export keeps a carriage return in an item name instead of turning
  it into a line feed.

### Security

- The app lock no longer opens without asking on a device with no screen
  lock or Windows Hello. On such a device the lock can't be turned on, and
  Settings says why. If the lock was already on and the device's screen lock
  is removed, Worthly stays locked and asks you to set one up again; nothing
  is deleted.

### Compatibility

- If you turned the app lock on in 1.0 on a device without a screen lock or
  Windows Hello, Worthly now stays locked until you set one up in the
  device settings. Your data is kept.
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
- Mock tests with mocktail for storage, the rate source, the device and the
  unlock prompt.
- Fuzz tests for CSV and .xlsx import and export, backups, saved data,
  rates and amount and date parsing, with a weekly Fuzz workflow.
- CI reports line coverage and fails below 75%.
- Each release comes with an SBOM, a list of everything the app is built
  from, in CycloneDX and SPDX formats. The release stops if any of it has a
  known vulnerability.
- A Dependency check workflow looks up every package in `pubspec.lock` in
  the OSV vulnerability database on each pull request and weekly.

## 1.0.1

- Android builds are now signed with the project's own key. If you installed
  the 1.0.0 APK, save a backup file in Settings, uninstall the app, install
  1.0.1 and restore the backup. This is needed only once.