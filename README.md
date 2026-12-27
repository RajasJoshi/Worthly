# Worthly

A free, open-source net worth logger for **Windows, macOS, Linux and Android**.

Once in a while, record each thing you own or owe, in its own currency.
Worthly converts everything to your home currency at that day's exchange
rates and shows how your net worth changed, split into what came from your
balances (money in, out and market moves) and what came from exchange rates.

- Any of 30 major currencies, with rates from the European Central Bank
- Net worth chart, history of entries and a breakdown by type and by
  currency, with each change also shown as a percentage
- Growth by type over 6 months, a year or all entries, with a chart for
  each type and how much came from exchange rates
- A report for each year: where net worth started and ended, the change
  and how each type grew
- A projection of where net worth is heading if its trend holds, saying
  how many entries it comes from
- Optional money added with each entry, to see how much you saved and how
  much your money grew
- A type for each item, such as cash, stocks, retirement or a mortgage,
  plus account types from India, the UK, the US, Canada and Australia
  (fixed deposits, PPF, ISAs, 401(k)s and more)
- Amounts entered the way each type is measured: gold and other metals
  by weight (grams, kilograms, troy ounces or tolas) times a price, crypto
  by coins, shares and funds by units if you like, and anything else,
  including ISAs, pensions and other account types, by value
- Live prices, if you link an item to one: gold and silver by purity
  (24, 22 or 18 carat and more) with India's import duty added for
  rupees, coins such as Bitcoin, Indian mutual fund NAVs from AMFI, and
  shares or ETFs from Alpha Vantage with your own free key. A new entry
  fills them in; typing a price still works, and so does the app offline
- "Show in" any currency without changing your home currency
- Indian (₹2,50,000) or international (₹250,000) grouping for rupees
- A net worth goal, with how far along you are and, if you set a date,
  about how much to add each month
- A reminder to log your balances every week, month or 3 months, as a
  notification on Android and a note in the app everywhere
- Import from a spreadsheet (.xlsx or CSV) and export to .xlsx or CSV
- Backup files, optionally protected with a password, and automatic
  backups to a folder you pick, such as one Proton Drive syncs. Every
  backup is read back and checked before it counts
- Optional app lock with the device PIN or fingerprint, and hidden amounts
- Updates on Android for the copy from GitHub: a pop-up asks, then the
  app pauses while the update is checked against the release's checksums
  and handed to Android's own update dialog. On Windows, macOS and Linux
  it says when a new version is out, with a button to download it
- Light and dark themes, a choice of accent colours, wallpaper colours on
  Android 12 and later, and a true black dark mode for OLED screens
- Labels for screen readers, and every screen fits at large text sizes,
  up to 200%

![The Log screen on a computer, with example data](docs/screenshots/desktop-log.png)

| Log | New entry | Yearly report | Settings, dark |
| --- | --- | --- | --- |
| <img src="docs/screenshots/phone-log.png" alt="The Log on a phone: net worth, the change since the last entry, the goal and the chart" width="200"> | <img src="docs/screenshots/phone-entry.png" alt="A new entry on a phone, with gold entered as a weight times a price per gram and Bitcoin as coins times a price" width="200"> | <img src="docs/screenshots/phone-year.png" alt="The report for 2026 on a phone: start and end of the year, the change and growth by type" width="200"> | <img src="docs/screenshots/phone-settings-dark.png" alt="Settings on a phone in the true black dark mode with the teal accent colour" width="200"> |

All screenshots use made-up example data.

Source code: <https://github.com/RajasJoshi/Worthly> ·
Report a problem: <https://github.com/RajasJoshi/Worthly/issues>

## Privacy

There is no account and no server. Your entries stay in one file on your
device. The app asks [Frankfurter](https://frankfurter.dev) for exchange
rates, sending a date and a currency code and nothing else. The copies
from GitHub also ask GitHub whether a new version is out, which you can
turn off in Settings. Live prices, for items you link to one, ask for one
file per currency and day (gold, silver and coins) or one file of every
Indian fund, so nothing says what you hold; share prices name the symbol
to Alpha Vantage. No request carries an amount. See
[PRIVACY.md](PRIVACY.md).

The app does not sync. To keep a copy elsewhere, turn on **Settings →
Back up automatically** and pick a folder your cloud drive keeps in sync,
or use **Save a backup file** and upload the file yourself. To move to a
new device, install the app there and choose **Restore from a backup**.

## Backups

**Automatic backups.** After each change, Worthly writes a backup to the
folder you picked, named for the day (`worthly-auto-2026-12-24.json`, or
`.locked.json` with a password), and keeps the newest 10 days. Changes on
the same day replace that day's file. It only ever deletes files with
that kind of name. When Worthly opens with nothing new to back up, it
reads the newest backup in the folder again to check it is still there
and still opens. If a backup or a check fails, the Log says so, with
**Try again**.

**The restore check.** A backup only counts once Worthly has read it back
from where it was written, opened it the way **Restore from a backup**
would (with the password, if it has one) and found the same data. A
backup saved by hand is checked the same way before it is handed to the
save dialog. **Check a backup file** does the same for any backup file,
such as one downloaded from a cloud drive on a new device, and says what
it holds compared with your data now, without changing anything.

**Passwords.** With **Protect with a password** on, Worthly asks for a
password once, when automatic backups are turned on, and keeps the key
made from it in its own folder on this device (never in a backup), so it
needn't ask each time. Restoring one of those backups on another device
takes the password. Turning protection on later locks the backups from
then on; earlier ones stay as they were.

**Proton Drive.** Worthly can't upload to Proton Drive itself: Proton has
no public API or SDK that other apps may use for this. Instead, pick a
folder that Proton Drive's own app keeps in sync:

- **Windows and macOS:** a folder inside the Proton Drive folder the
  Proton Drive app made.
- **Linux:** Proton Drive has no sync app yet. Pick a local folder and
  copy it with `rclone` (its `protondrive` backend) or Proton's
  command-line app, for example on a timer.
- **Android:** Proton Drive's app doesn't appear in Android's folder
  picker, so automatic backups go to a folder on the phone. To put a copy
  in Proton Drive, use **Save a backup file** and pick Proton Drive in the
  save screen.

Another cloud drive whose app syncs a folder (Nextcloud, Syncthing,
OneDrive and others) works the same way.

## Updates on Android

When a new version is out, the copy from GitHub asks in a pop-up whether
to install it. Tap **Install** and Worthly pauses behind a full-screen
overlay while it downloads the update, checks its size and SHA-256
against the release's `SHA256SUMS.txt`, and hands it to Android. Android
then shows its own "Do you want to update this app?" dialog; Worthly
closes while it installs, and a notification says when it's done. If you
cancel Android's dialog, the overlay closes and nothing changes. **Not
now** asks again at the next check, when Worthly opens or a day later.

The first time, Android asks you to allow Worthly to install apps and
opens the setting; allow it and come back.

To make installing quick, Worthly downloads a new version ahead of time
on Wi-Fi or another network that doesn't cost money: while it is open,
and once a day in the background with the battery not low. A notification
says when an update is ready. It never installs without your yes. Turn
the downloads off in **Settings → Download updates on Wi-Fi**.

Android installs an update only if it is signed with the same key as the
Worthly you have. Copies of 1.3.0 and earlier can't update this way, so
install the next version from the release page once.

## Checking a download

From 1.3.0, every file on a GitHub release comes with a signed record of
how it was built: which repository, workflow, tag and commit made it, on
GitHub's own machines. To check a file you downloaded, use the
[GitHub CLI](https://cli.github.com), signed in with `gh auth login`:

```sh
gh attestation verify worthly-v1.5.0-android.apk \
  --repo RajasJoshi/Worthly \
  --signer-workflow RajasJoshi/Worthly/.github/workflows/release.yml
```

If the file was changed after the build, or came from somewhere else, the
check fails. Each release's SBOM is linked to its downloads the same way.
See [docs/RELEASING.md](docs/RELEASING.md#build-provenance) for more.

## Building from source

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or
later (Dart 3.14).

```sh
flutter pub get
flutter test            # unit and widget tests
flutter run -d linux    # or windows, macos, or an Android device
```

Release builds:

```sh
flutter build apk --release        # Android APK
flutter build appbundle --release  # Android App Bundle, for Google Play
flutter build linux --release
flutter build windows --release    # on Windows
flutter build macos --release      # on macOS
```

Linux needs GTK 3 development files (on Debian or Ubuntu:
`sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev`).

Publishing a release, signing and app store notes are in
[docs/RELEASING.md](docs/RELEASING.md).

## How it works

| Part | Where |
| --- | --- |
| Data model and JSON format | `lib/src/model.dart` |
| Item types and account types | `lib/src/asset_class.dart` |
| Weights, units and prices | `lib/src/holding.dart` |
| Totals, change split, breakdown | `lib/src/calc.dart` |
| Growth by type over a range | `lib/src/growth.dart` |
| Yearly reports | `lib/src/yearly.dart` |
| Projection on the chart | `lib/src/projection.dart` |
| Net worth goal and progress | `lib/src/goal.dart` |
| Reminders to log | `lib/src/reminders.dart`, `android/.../Reminders.kt` |
| Saving and growth from money added | `lib/src/savings.dart` |
| Exchange rates (Frankfurter) | `lib/src/rates.dart` |
| Live prices and their sources | `lib/src/live_prices.dart`, `lib/src/price_link.dart`, `lib/src/ui/live_price_ui.dart` |
| Update check and install | `lib/src/updates.dart`, `android/.../UpdateInstaller.kt` |
| Update pop-up and overlay | `lib/src/ui/update_ui.dart` |
| Downloading updates ahead on Android | `android/.../AutoUpdates.kt` |
| Backup files and encryption | `lib/src/backup.dart` |
| Automatic backups and their folders | `lib/src/auto_backup.dart`, `lib/src/backup_folders.dart` |
| Spreadsheet import and export | `lib/src/import.dart`, `lib/src/export.dart`, `lib/src/xlsx.dart`, `lib/src/csv.dart` |
| Saving on the device | `lib/src/storage.dart` |
| App state | `lib/src/app_state.dart` |
| Colour themes and wallpaper colours | `lib/src/ui/theme.dart`, `lib/src/wallpaper_colours.dart`, `android/.../ThemeColours.kt` |
| Screens | `lib/src/ui/` |

**Change split.** Between two entries, the balance part values both entries'
items at the *earlier* entry's rates, so it shows what changed if rates had
stood still. The rest of the change is put down to exchange rates.

**Growth by type.** Over a range of entries, each type's change is split the
same way between each entry and the next, and the parts are added up. So a
type's balance and exchange rate parts add up to its whole change, and the
types' changes add up to the change in net worth. A debt counts by what it
did to net worth: paying it down is a rise. Entries still waiting on rates
are left out, as on the chart.

**Yearly reports.** Each calendar year runs from the last entry before it to
its own last entry, so one year ends where the next starts and the years add
up to the change over all your entries. The first year starts at your first
entry. A year without entries is left out, and the next one runs from the
last entry before the gap. Within a year, growth by type works as above.

**Saving and growth.** An entry can record the money added since the entry
before it: new money put in, or taken out as a negative amount. Worthly
doesn't know your income, so it can't show saving as a share of it. Saving
per month is the money added, on average, over the changes that have it,
shown once they cover four weeks or more. Growth is the rest of each
change: markets, interest, fees and exchange rates. Growth as a percentage
takes each change's growth against the net worth it started from plus half
the money added, then compounds them. A change counts only when its entry,
and any entry still waiting on rates since the one before, has money added;
otherwise the section says how many it covers. The JSON keeps it as
`"added": {"amount": 1500, "currency": "USD"}` on the entry, left out when
there is none. Worthly 1.2 reads these files but drops money added if it
saves them.

**Types.** Every item has one broad type (cash and bank, stocks and funds,
bonds, retirement, property, vehicles, crypto, gold and metals, other
assets; loans, mortgage, credit cards, other debts). A debt type is what
makes an item count as owed. An item can also have an account type from one
country, such as an Indian fixed deposit or a UK Stocks and Shares ISA. Each
account type counts as one broad type (a fixed deposit counts as cash and
bank), so the totals by type compare across countries. To add an account
type, add it to `accountKinds` in `lib/src/asset_class.dart`; never change
an existing id. Items saved by Worthly 1.0 have no type and show as "Other
assets" or "Other debts", and files written now still open in 1.0.

**Weight and units.** Each type has the ways it can be entered, the first
being where a new item starts: gold and metals by weight (or units, or
value), crypto by coins (or value), stocks, bonds and retirement by value
(or units), other assets by value, units or weight, and cash, property,
vehicles and debts by value only. An account type, such as a Stocks and
Shares ISA, a pension, PPF or a 401(k), is entered by value only whatever
it holds, since its statement gives one balance; sovereign gold bonds are
the exception and start with units. Digital gold, gold funds and ETFs are gold entered by value or units. An
item entered by weight or units stores its quantity, unit and the price of
one unit, and its value is always the quantity times the price, so every
total, chart and report reads the value as before. A new entry carries the
quantity and the last price forward; you type the new price, or link the
item to a live price (below). The JSON keeps
`"holding": {"quantity": 20, "unit": "g", "price": 7500}` on the item next
to its `"value"`, left out for items entered by value. Worthly 1.3 and
earlier read the value and ignore the rest, and drop it if they save the
file, so those items come back as values. A unit a later version adds is
dropped the same way, keeping the value.

**Live prices.** An item entered by weight or units can be linked to a
price, kept on the item as `"live"` and carried to the next entry with
the holding. A new entry then fetches the day's prices, unless
**Settings → Live prices** turns that off; **Update prices** fetches them
any time. Each source is asked once per entry:

| What | Source | What the request sends |
| --- | --- | --- |
| Gold, silver, coins | [exchange-api](https://github.com/fawazahmed0/exchange-api) via jsDelivr, its own mirror if that fails | The currency and the date: one file per currency, with every metal and coin in it |
| Indian mutual funds | [AMFI](https://www.amfiindia.com)'s NAVAll.txt | Nothing: the same file for everyone |
| Shares and ETFs | [Alpha Vantage](https://www.alphavantage.co) GLOBAL_QUOTE | The symbol and your key, one request per symbol |

Gold and silver are priced per troy ounce of pure metal; Worthly turns
that into the item's unit (grams, kilograms, troy ounces or tolas, or
grams per unit for sovereign gold bonds and coins), times the purity,
plus a premium. In rupees the premium starts at 15%, India's import duty
since 13 May 2026 (10% basic customs duty and a 5% cess); elsewhere it
starts at 0. Indian shops can sell a little above or below that, so the
premium can be changed per currency and metal in Settings. GST isn't
added, as it is paid when buying, not part of what you own. Platinum and
palladium have no free source, so they stay typed.

exchange-api is a free volunteer project with no key or stated limit,
updated daily; it doesn't name its upstream, and a day can be missing,
so Worthly tries the two days before and says which day a price is for.
AMFI and Alpha Vantage give only the latest close, so for an entry dated
before today those prices stay typed. Alpha Vantage's free key allows 25
requests a day; it is kept in `price-keys.json` beside the data file,
owner-only on Linux and macOS, and never in the data file or a backup.
For London symbols (`.LON`) quoted in pence, the link can divide by 100.
Account types other than sovereign gold bonds stay entered by value, as
they hold many things and have no single price. A link from a newer
version, or one that no longer fits how the item is entered, is dropped
and the typed price kept. Worthly 1.5 and earlier ignore `"live"`, and
drop it if they save the file.

**Backups.** A backup is the app's JSON data. With a password, it is
encrypted with AES-256-GCM using a key derived by PBKDF2-HMAC-SHA512
(210,000 iterations, random salt). A forgotten password cannot be recovered.
Automatic backups keep the derived key, its salt and round count in
`backup-key.json` beside the data file, owner-only on Linux and macOS, and
give each file a new nonce; the file format is the same, so restore
derives the key from the password as usual. The folder is a plain path on
Linux and Windows, a path plus a security-scoped bookmark on macOS (the
App Sandbox allows a picked folder only until the app quits), and a
Storage Access Framework tree with a kept permission on Android
(`BackupFolders.kt`).

**State.** The app uses Flutter's built-in `ChangeNotifier`; there is no
state-management package. Every change is written at once, to a temporary
file that then replaces the data file.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md)
and the [Code of Conduct](CODE_OF_CONDUCT.md). To report a security problem,
see [SECURITY.md](SECURITY.md).

## Licence

Copyright 2026 The Worthly authors.

Licensed under the [Apache License, Version 2.0](LICENSE). Exchange rates
are the European Central Bank's reference rates, served by Frankfurter.
Live prices come from exchange-api, AMFI and Alpha Vantage, and are for
information only.
