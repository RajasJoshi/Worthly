// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Data model: a log of dated entries. Each entry lists the items the user
/// owns or owes on that date, with the exchange rates used for that date.
library;

import 'asset_class.dart';
import 'goal.dart';
import 'holding.dart';
import 'price_link.dart';
import 'reminders.dart';

export 'asset_class.dart';
export 'holding.dart';
export 'price_link.dart';
export 'goal.dart' show Goal;
export 'reminders.dart' show ReminderEvery;

/// One thing the user owns or owes, as recorded in one entry.
class Item {
  /// [type] decides whether the item is owed. [owed] is used only when no
  /// type is given, to pick "Other assets" or "Other debts". When [kind] is
  /// given, its own type wins over [type], so an item never carries a type
  /// that disagrees with its account type.
  ///
  /// With a [holding], [value] should be the holding's value; [Item.held]
  /// works it out.
  const Item({
    required this.name,
    required this.currency,
    required this.value,
    AssetClass? type,
    this.kind,
    bool owed = false,
    this.holding,
    this.live,
  }) : _type = type ?? (owed ? AssetClass.otherDebt : AssetClass.otherAsset);

  /// An item entered as a quantity and a price, worth their product.
  Item.held({
    required String name,
    required String currency,
    required Holding holding,
    AssetClass? type,
    AccountKind? kind,
    PriceLink? live,
  }) : this(
         name: name,
         currency: currency,
         value: holding.value,
         type: type,
         kind: kind,
         holding: holding,
         live: live,
       );

  Item.ofKind({
    required String name,
    required String currency,
    required double value,
    required AccountKind kind,
  }) : this(
         name: name,
         currency: currency,
         value: value,
         type: kind.type,
         kind: kind,
       );

  final String name;

  /// ISO 4217 code, such as `USD` or `INR`.
  final String currency;

  /// Amount in [currency]. Always zero or more; [owed] decides the sign.
  final double value;

  /// What kind of thing this is, such as stocks or a mortgage. Totals by
  /// type use this. Always the account type's own type when there is one.
  AssetClass get type => kind?.type ?? _type;
  final AssetClass _type;

  /// The country-specific account type, such as an Indian fixed deposit or
  /// a UK Cash ISA, if the user picked one.
  final AccountKind? kind;

  /// The weight or count held and the price of one unit, for an item
  /// entered that way, such as 20 g of gold at ₹7,500 a gram. Null for an
  /// item entered by value. [value] is always the holding's value.
  final Holding? holding;

  /// Where the price of one unit can be fetched from, for an item with a
  /// [holding] whose price the user linked, such as gold of 22 carats or
  /// a fund's scheme code. It carries to the next entry with the holding.
  final PriceLink? live;

  /// How the amount was entered.
  AmountMode get mode => holding?.mode ?? AmountMode.value;

  /// The most specific name of the type, such as "Fixed deposit".
  String get typeLabel => kind?.label ?? type.label;

  /// True for a loan, mortgage or card balance, which is subtracted.
  bool get owed => type.owed;

  /// The value with its sign: negative when owed.
  double get signedValue => owed ? -value : value;

  /// Matches the same item across entries.
  String get key => '${name.trim().toLowerCase()}|$currency';

  /// Keeps the type and account type. A new [value] drops the holding and
  /// its live price, since the two would no longer agree.
  Item copyWith({String? name, String? currency, double? value}) => Item(
    name: name ?? this.name,
    currency: currency ?? this.currency,
    value: value ?? this.value,
    type: type,
    kind: kind,
    holding: value == null ? holding : null,
    live: value == null ? live : null,
  );

  /// `owed` is still written so that Worthly 1.0 reads the totals right.
  /// `value` is always written, even with a holding, so versions before
  /// 1.4 read the right amount. They ignore `holding`, and drop it if they
  /// save the file.
  Map<String, dynamic> toJson() => {
    'name': name,
    'currency': currency,
    'value': value,
    if (owed) 'owed': true,
    'type': type.id,
    if (kind != null) 'kind': kind!.id,
    if (holding != null) 'holding': holding!.toJson(),
    // Versions before 1.6 ignore this, and drop it if they save.
    if (holding != null && live != null) 'live': live!.toJson(),
  };

  /// A missing type (files from 1.0), or one this version doesn't know, is
  /// read as "Other assets" or "Other debts". A type that disagrees with
  /// `owed` gives way to it, so totals never change sign. An unknown
  /// account type is dropped and the stored type kept.
  ///
  /// A holding is kept when its unit is known and the type can be entered
  /// that way; the value is then worked out from it, so the two always
  /// agree. Otherwise the stored value is used, as for any other item.
  factory Item.fromJson(Map<String, dynamic> j) {
    final owed = j['owed'] as bool? ?? false;
    final kind = AccountKind.fromId(j['kind'] as String?);
    final type = kind?.type ?? AssetClass.fromId(j['type'] as String?);
    final fits = type != null && type.owed == owed;
    final finalType = fits ? type : AssetClass.fallback(owed: owed);
    final finalKind = fits ? kind : null;
    final holding = Holding.fromJson(j['holding']);
    final keep =
        holding != null &&
        amountModes(finalType, kind: finalKind).contains(holding.mode);
    final currency = j['currency'] as String;
    final live = keep ? PriceLink.fromJson(j['live']) : null;
    return Item(
      name: j['name'] as String,
      currency: currency,
      value: keep ? holding.value : (j['value'] as num).toDouble(),
      type: finalType,
      kind: finalKind,
      holding: keep ? holding : null,
      live: live != null && live.fits(holding!.unit, currency) ? live : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Item &&
      other.name == name &&
      other.currency == currency &&
      other.value == value &&
      other.type == type &&
      other.kind == kind &&
      other.holding == holding &&
      other.live == live;

  @override
  int get hashCode =>
      Object.hash(name, currency, value, type, kind, holding, live);
}

/// Exchange rates saved with an entry.
///
/// [values] maps a currency code to what one unit of it is worth in [base].
/// The base itself is always 1 and need not be listed.
class Rates {
  const Rates({
    required this.base,
    this.values = const {},
    this.publishedOn,
    this.manual = false,
  });

  final String base;
  final Map<String, double> values;

  /// The date the source published these rates, which can be earlier than
  /// the entry's date (weekends, holidays). Null for typed rates.
  final DateTime? publishedOn;

  /// True if the user typed or changed any rate.
  final bool manual;

  /// Value of one unit of [code] in [base], or null if unknown.
  double? unit(String code) => code == base ? 1 : values[code];

  bool has(String code) => unit(code) != null;

  /// Converts [amount] from [from] to [to], or null if a rate is missing.
  double? convert(double amount, String from, String to) {
    if (from == to) return amount;
    final f = unit(from);
    final t = unit(to);
    if (f == null || t == null || t == 0) return null;
    return amount * f / t;
  }

  /// How many [quote] units one unit of [code] is worth, for display
  /// (for example €1 = $1.08).
  double? price(String code, String quote) => convert(1, code, quote);

  Rates withValue(String code, double unitInBase) => Rates(
    base: base,
    values: {...values, code: unitInBase},
    publishedOn: publishedOn,
    manual: true,
  );

  Map<String, dynamic> toJson() => {
    'base': base,
    'values': values,
    if (publishedOn != null) 'publishedOn': formatIsoDate(publishedOn!),
    if (manual) 'manual': true,
  };

  factory Rates.fromJson(Map<String, dynamic> j) => Rates(
    base: j['base'] as String,
    values: {
      for (final e in (j['values'] as Map<String, dynamic>? ?? {}).entries)
        e.key: (e.value as num).toDouble(),
    },
    publishedOn: j['publishedOn'] == null
        ? null
        : DateTime.parse(j['publishedOn'] as String),
    manual: j['manual'] as bool? ?? false,
  );
}

/// New money put in, or taken out, between the previous entry and this
/// one, such as savings from pay moved into accounts. It is what lets
/// Worthly tell saving apart from growth: the rest of the change in net
/// worth came from markets, interest and exchange rates.
class MoneyAdded {
  const MoneyAdded(this.amount, this.currency);

  /// Negative when more was taken out than put in.
  final double amount;

  /// ISO 4217 code, such as `INR`.
  final String currency;

  Map<String, dynamic> toJson() => {'amount': amount, 'currency': currency};

  /// Null when [j] isn't money added as Worthly writes it, so an odd value
  /// never stops the rest of the file from being read.
  static MoneyAdded? fromJson(Object? j) {
    if (j is! Map) return null;
    final amount = j['amount'];
    final currency = j['currency'];
    if (amount is! num || currency is! String || currency.isEmpty) return null;
    return MoneyAdded(amount.toDouble(), currency);
  }

  @override
  bool operator ==(Object other) =>
      other is MoneyAdded &&
      other.amount == amount &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(amount, currency);
}

/// Everything recorded for one date.
class Entry {
  Entry({
    required this.id,
    required DateTime date,
    required this.rates,
    required this.items,
    this.added,
  }) : date = dateOnly(date);

  final String id;
  final DateTime date;
  final Rates rates;
  final List<Item> items;

  /// Money put in or taken out since the previous entry, if the user
  /// recorded it. Null for entries where it wasn't recorded, which are
  /// shown as before.
  final MoneyAdded? added;

  /// Currencies used by this entry's items.
  Set<String> get currencies => {for (final i in items) i.currency};

  /// Currencies whose rate is still unknown, given the currency to show.
  Set<String> missingRates(String view) => {
    for (final c in {...currencies, view})
      if (!rates.has(c)) c,
  };

  /// Keeps the money added unless [added] is given, or [clearAdded] is
  /// true.
  Entry copyWith({
    DateTime? date,
    Rates? rates,
    List<Item>? items,
    MoneyAdded? added,
    bool clearAdded = false,
  }) => Entry(
    id: id,
    date: date ?? this.date,
    rates: rates ?? this.rates,
    items: items ?? this.items,
    added: clearAdded ? null : added ?? this.added,
  );

  /// `added` is left out when it wasn't recorded, so files without it stay
  /// as they were. Worthly 1.2 and earlier read such a file and ignore it.
  Map<String, dynamic> toJson() => {
    'id': id,
    'date': formatIsoDate(date),
    'rates': rates.toJson(),
    'items': [for (final i in items) i.toJson()],
    if (added != null) 'added': added!.toJson(),
  };

  factory Entry.fromJson(Map<String, dynamic> j) => Entry(
    id: j['id'] as String,
    date: DateTime.parse(j['date'] as String),
    rates: Rates.fromJson(j['rates'] as Map<String, dynamic>),
    items: [
      for (final i in j['items'] as List)
        Item.fromJson(i as Map<String, dynamic>),
    ],
    added: MoneyAdded.fromJson(j['added']),
  );
}

enum Appearance { system, light, dark }

/// The app's accent colour. [wallpaper] takes its colours from the
/// wallpaper on Android 12 and later, and shows [green] where the system
/// gives none.
enum Accent {
  green,
  teal,
  blue,
  indigo,
  purple,
  slate,
  wallpaper;

  static Accent fromId(Object? id) =>
      values.firstWhere((a) => a.name == id, orElse: () => green);
}

class Settings {
  const Settings({
    this.homeCurrency,
    this.indianGrouping = true,
    this.appearance = Appearance.system,
    this.accent = Accent.green,
    this.trueBlack = false,
    this.reminder = ReminderEvery.month,
    this.lockApp = false,
    this.hideOnOpen = false,
    this.passwordBackups = true,
    this.checkForUpdates = true,
    this.downloadUpdates = true,
    this.lastBackupAt,
    this.autoBackup = false,
    this.backupFolder,
    this.backupStatus,
    this.livePrices = true,
    this.metalPremiums = const MetalPremiums(),
  });

  /// Null until the user finishes the welcome screen.
  final String? homeCurrency;

  /// Group rupee amounts the Indian way (₹2,50,000).
  final bool indianGrouping;
  final Appearance appearance;
  final Accent accent;

  /// Pure black backgrounds in dark mode, for OLED screens.
  final bool trueBlack;

  /// How long after the last entry to remind the user to log balances.
  final ReminderEvery reminder;
  final bool lockApp;
  final bool hideOnOpen;
  final bool passwordBackups;

  /// Ask GitHub for a newer release when the app opens, and when it comes
  /// back to the front a day or more after the last check.
  final bool checkForUpdates;

  /// On Android, download a new release on Wi-Fi before the user asks, so
  /// installing is quick. It never installs without asking. Only counts
  /// while [checkForUpdates] is on.
  final bool downloadUpdates;
  final DateTime? lastBackupAt;

  /// Write a backup to [backupFolder] after each change. Like the lock and
  /// update settings, these belong to this device, and a restore keeps them.
  final bool autoBackup;
  final BackupFolder? backupFolder;

  /// How the last automatic backup went.
  final BackupStatus? backupStatus;

  /// Fetch live prices for linked items when a new entry starts. Like the
  /// update check, this is about what this device sends, and a restore
  /// keeps it.
  final bool livePrices;

  /// The percentages the user set on top of the world price of gold and
  /// silver, by currency.
  final MetalPremiums metalPremiums;

  Settings copyWith({
    String? homeCurrency,
    bool? indianGrouping,
    Appearance? appearance,
    Accent? accent,
    bool? trueBlack,
    ReminderEvery? reminder,
    bool? lockApp,
    bool? hideOnOpen,
    bool? passwordBackups,
    bool? checkForUpdates,
    bool? downloadUpdates,
    DateTime? lastBackupAt,
    bool? autoBackup,
    BackupFolder? backupFolder,
    BackupStatus? backupStatus,
    bool? livePrices,
    MetalPremiums? metalPremiums,
  }) => Settings(
    homeCurrency: homeCurrency ?? this.homeCurrency,
    indianGrouping: indianGrouping ?? this.indianGrouping,
    appearance: appearance ?? this.appearance,
    accent: accent ?? this.accent,
    trueBlack: trueBlack ?? this.trueBlack,
    reminder: reminder ?? this.reminder,
    lockApp: lockApp ?? this.lockApp,
    hideOnOpen: hideOnOpen ?? this.hideOnOpen,
    passwordBackups: passwordBackups ?? this.passwordBackups,
    checkForUpdates: checkForUpdates ?? this.checkForUpdates,
    downloadUpdates: downloadUpdates ?? this.downloadUpdates,
    lastBackupAt: lastBackupAt ?? this.lastBackupAt,
    autoBackup: autoBackup ?? this.autoBackup,
    backupFolder: backupFolder ?? this.backupFolder,
    backupStatus: backupStatus ?? this.backupStatus,
    livePrices: livePrices ?? this.livePrices,
    metalPremiums: metalPremiums ?? this.metalPremiums,
  );

  Map<String, dynamic> toJson() => {
    if (homeCurrency != null) 'homeCurrency': homeCurrency,
    'indianGrouping': indianGrouping,
    'appearance': appearance.name,
    'accent': accent.name,
    'trueBlack': trueBlack,
    // Versions before 1.3 read only this on-or-off setting. They remind
    // monthly when it is on.
    'monthlyReminder': reminder != ReminderEvery.off,
    'reminder': reminder.id,
    'lockApp': lockApp,
    'hideOnOpen': hideOnOpen,
    'passwordBackups': passwordBackups,
    'checkForUpdates': checkForUpdates,
    'downloadUpdates': downloadUpdates,
    if (lastBackupAt != null)
      'lastBackupAt': lastBackupAt!.toUtc().toIso8601String(),
    // Versions before 1.5 ignore these, and drop them if they save.
    if (autoBackup) 'autoBackup': autoBackup,
    if (backupFolder != null) 'backupFolder': backupFolder!.toJson(),
    if (backupStatus != null) 'backupStatus': backupStatus!.toJson(),
    // Versions before 1.6 ignore these, and drop them if they save.
    if (!livePrices) 'livePrices': false,
    if (!metalPremiums.isEmpty) 'metalPremiums': metalPremiums.toJson(),
  };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    homeCurrency: j['homeCurrency'] as String?,
    indianGrouping: j['indianGrouping'] as bool? ?? true,
    appearance: Appearance.values.firstWhere(
      (a) => a.name == j['appearance'],
      orElse: () => Appearance.system,
    ),
    accent: Accent.fromId(j['accent']),
    trueBlack: j['trueBlack'] as bool? ?? false,
    // Files from before 1.3 have only the on-or-off setting.
    reminder:
        ReminderEvery.fromId(j['reminder']) ??
        ((j['monthlyReminder'] as bool? ?? true)
            ? ReminderEvery.month
            : ReminderEvery.off),
    lockApp: j['lockApp'] as bool? ?? false,
    hideOnOpen: j['hideOnOpen'] as bool? ?? false,
    passwordBackups: j['passwordBackups'] as bool? ?? true,
    checkForUpdates: j['checkForUpdates'] as bool? ?? true,
    downloadUpdates: j['downloadUpdates'] as bool? ?? true,
    lastBackupAt: j['lastBackupAt'] == null
        ? null
        : DateTime.parse(j['lastBackupAt'] as String).toLocal(),
    autoBackup: j['autoBackup'] as bool? ?? false,
    backupFolder: BackupFolder.fromJson(j['backupFolder']),
    backupStatus: BackupStatus.fromJson(j['backupStatus']),
    livePrices: j['livePrices'] as bool? ?? true,
    metalPremiums: MetalPremiums.fromJson(j['metalPremiums']),
  );
}

/// A folder automatic backups go to. [id] is a path on a computer and a
/// folder link (a content URI) on Android. [access] is what macOS needs
/// to open the folder again after Worthly restarts.
class BackupFolder {
  const BackupFolder({required this.id, required this.name, this.access});

  final String id;

  /// What to call the folder on screen.
  final String name;
  final String? access;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (access != null) 'access': access,
  };

  static BackupFolder? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final id = j['id'], name = j['name'], access = j['access'];
    if (id is! String || id.isEmpty || name is! String) return null;
    return BackupFolder(
      id: id,
      name: name,
      access: access is String ? access : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BackupFolder &&
      other.id == id &&
      other.name == name &&
      other.access == access;

  @override
  int get hashCode => Object.hash(id, name, access);
}

/// How an automatic backup, or the check of one, went.
class BackupStatus {
  const BackupStatus({required this.at, this.file, this.problem});

  /// When the backup was written, or checked.
  final DateTime at;

  /// The file's name, when one was written and checked.
  final String? file;

  /// What went wrong, or null when the backup was written, read back and
  /// matched the data.
  final String? problem;

  bool get ok => problem == null;

  Map<String, dynamic> toJson() => {
    'at': at.toUtc().toIso8601String(),
    if (file != null) 'file': file,
    if (problem != null) 'problem': problem,
  };

  static BackupStatus? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final at = DateTime.tryParse(j['at'] as String? ?? '');
    if (at == null) return null;
    final file = j['file'], problem = j['problem'];
    return BackupStatus(
      at: at.toLocal(),
      file: file is String ? file : null,
      problem: problem is String ? problem : null,
    );
  }
}

/// Everything the app stores.
class AppData {
  AppData({
    this.settings = const Settings(),
    List<Entry>? entries,
    this.changedAt,
    this.goal,
  }) : entries = sortEntries(entries ?? const []);

  static const formatVersion = 1;

  final Settings settings;

  /// Oldest first.
  final List<Entry> entries;

  /// When an entry or the goal was last added, changed or deleted.
  final DateTime? changedAt;

  /// The net worth the user is aiming for, if they set one. Versions
  /// before 1.3 ignore it, and drop it if they save the file.
  final Goal? goal;

  /// True if entries changed after the last backup file was saved.
  bool get needsBackup =>
      changedAt != null &&
      (settings.lastBackupAt == null ||
          changedAt!.isAfter(settings.lastBackupAt!));

  AppData copyWith({
    Settings? settings,
    List<Entry>? entries,
    DateTime? changedAt,
  }) => AppData(
    settings: settings ?? this.settings,
    entries: entries ?? this.entries,
    changedAt: changedAt ?? this.changedAt,
    goal: goal,
  );

  /// The same data with [goal] set, or with no goal when null.
  AppData withGoal(Goal? goal) => AppData(
    settings: settings,
    entries: entries,
    changedAt: changedAt,
    goal: goal,
  );

  Map<String, dynamic> toJson() => {
    'format': 'worthly',
    'version': formatVersion,
    'settings': settings.toJson(),
    if (changedAt != null) 'changedAt': changedAt!.toUtc().toIso8601String(),
    if (goal != null) 'goal': goal!.toJson(),
    'entries': [for (final e in entries) e.toJson()],
  };

  factory AppData.fromJson(Map<String, dynamic> j) {
    final v = j['version'];
    if (v is! int) throw const FormatException('Not an Worthly file.');
    if (v > formatVersion) {
      throw const FormatException(
        'This file was made by a newer version of the app.',
      );
    }
    final data = AppData(
      settings: Settings.fromJson(
        j['settings'] as Map<String, dynamic>? ?? const {},
      ),
      changedAt: j['changedAt'] == null
          ? null
          : DateTime.parse(j['changedAt'] as String).toLocal(),
      goal: Goal.fromJson(j['goal']),
      entries: [
        for (final e in j['entries'] as List? ?? const [])
          Entry.fromJson(e as Map<String, dynamic>),
      ],
    );
    // JSON can hold numbers too large for a double, which read as
    // infinity. Such data could never be saved again, so refuse it now.
    for (final e in data.entries) {
      if (!e.items.every((i) => i.value.isFinite) ||
          !e.rates.values.values.every((r) => r.isFinite) ||
          !(e.added?.amount.isFinite ?? true)) {
        throw const FormatException(
          'This file has a number that is too large.',
        );
      }
    }
    return data;
  }
}

List<Entry> sortEntries(Iterable<Entry> entries) => List.unmodifiable(
  <Entry>[...entries]..sort((a, b) => a.date.compareTo(b.date)),
);

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String formatIsoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String newId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  _idCounter = (_idCounter + 1) % 100000;
  return '${now.toRadixString(36)}-${_idCounter.toRadixString(36)}';
}

int _idCounter = 0;
