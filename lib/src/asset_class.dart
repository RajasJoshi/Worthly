// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// What kind of thing each item is.
///
/// Every item has a broad [AssetClass], such as stocks or a mortgage, which
/// the totals by type use. It can also have an [AccountKind]: a product
/// from one country, such as an Indian fixed deposit or a UK Stocks and
/// Shares ISA. An account type always counts as one broad type, so totals
/// stay comparable across countries.
library;

enum AssetClass {
  cash('cash', 'Cash and bank', 'Savings, current accounts and deposits'),
  stocks('stocks', 'Stocks and funds', 'Shares, mutual funds and ETFs'),
  bonds('bonds', 'Bonds', 'Government and company bonds'),
  retirement('retirement', 'Retirement', 'Pension and provident funds'),
  property('property', 'Property', 'Homes and land'),
  vehicles('vehicles', 'Vehicles', 'Cars and bikes'),
  crypto('crypto', 'Crypto', 'Bitcoin and other coins'),
  metals('metals', 'Gold and metals', 'Gold, silver and other metals'),
  otherAsset('other', 'Other assets', 'Anything else you own'),
  loan('loan', 'Loans', 'Personal, car and student loans', owed: true),
  mortgage('mortgage', 'Mortgage', 'Home loans', owed: true),
  card('card', 'Credit cards', 'Card balances', owed: true),
  otherDebt('other-debt', 'Other debts', 'Anything else you owe', owed: true);

  const AssetClass(this.id, this.label, this.hint, {this.owed = false});

  /// Stored in files. Never change an existing id.
  final String id;

  /// Shown in the app and written to CSV.
  final String label;

  /// A few examples, shown under the label when picking.
  final String hint;

  /// True for a debt, which is subtracted from the total.
  final bool owed;

  static List<AssetClass> get assets => [
    for (final c in values)
      if (!c.owed) c,
  ];

  static List<AssetClass> get debts => [
    for (final c in values)
      if (c.owed) c,
  ];

  /// The type used when none is known, such as for items from 1.0.
  static AssetClass fallback({required bool owed}) =>
      owed ? otherDebt : otherAsset;

  /// The type stored as [id], or null if unknown (such as one from a newer
  /// version of the app).
  static AssetClass? fromId(String? id) {
    for (final c in values) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// A country with its own account types.
enum Region {
  india('India', 'INR'),
  uk('United Kingdom', 'GBP'),
  us('United States', 'USD'),
  canada('Canada', 'CAD'),
  australia('Australia', 'AUD');

  const Region(this.name, this.currency);
  final String name;
  final String currency;

  /// All regions, those whose currency is in [currencies] first and in
  /// that order, so the user's own country leads the list.
  static List<Region> ordered(Iterable<String> currencies) {
    final first = <Region>{
      for (final code in currencies)
        for (final r in values)
          if (r.currency == code) r,
    };
    return [
      ...first,
      for (final r in values)
        if (!first.contains(r)) r,
    ];
  }
}

/// An account or product type from one country. To add one, add it to
/// [accountKinds]; never change an existing id.
class AccountKind {
  const AccountKind(
    this.id,
    this.region,
    this.label,
    this.type,
    this.hint, {
    this.words = const [],
  });

  /// Stored in files, such as `in-fd`.
  final String id;
  final Region region;

  /// Short name, such as "Fixed deposit".
  final String label;

  /// The broad type it counts as in totals.
  final AssetClass type;
  final String hint;

  /// Lower-case words and phrases that name it in a spreadsheet, besides
  /// its label.
  final List<String> words;

  /// The label with its country, such as "Fixed deposit (India)", as
  /// written to CSV.
  String get fullLabel => '$label (${region.name})';

  static AccountKind? fromId(String? id) {
    for (final k in accountKinds) {
      if (k.id == id) return k;
    }
    return null;
  }

  static List<AccountKind> inRegion(Region r) => [
    for (final k in accountKinds)
      if (k.region == r) k,
  ];
}

const accountKinds = <AccountKind>[
  // India
  AccountKind(
    'in-fd',
    Region.india,
    'Fixed deposit',
    AssetClass.cash,
    'Bank or company FD',
    words: ['fd', 'fds', 'fixed deposit', 'fixed deposits'],
  ),
  AccountKind(
    'in-rd',
    Region.india,
    'Recurring deposit',
    AssetClass.cash,
    'Monthly bank deposits',
    words: ['rd', 'rds'],
  ),
  AccountKind(
    'in-mf',
    Region.india,
    'Mutual funds',
    AssetClass.stocks,
    'Equity, debt and hybrid funds, SIPs',
    words: ['mutual fund', 'mf', 'mfs', 'sip', 'sips', 'elss'],
  ),
  AccountKind(
    'in-demat',
    Region.india,
    'Demat shares',
    AssetClass.stocks,
    'Shares in a demat account',
    words: ['demat'],
  ),
  AccountKind(
    'in-ppf',
    Region.india,
    'PPF',
    AssetClass.retirement,
    'Public Provident Fund',
    words: ['public provident fund'],
  ),
  AccountKind(
    'in-epf',
    Region.india,
    'EPF',
    AssetClass.retirement,
    'Employees\' Provident Fund, VPF',
    words: ['vpf', 'pf', 'employees provident fund'],
  ),
  AccountKind(
    'in-nps',
    Region.india,
    'NPS',
    AssetClass.retirement,
    'National Pension System',
    words: ['national pension system'],
  ),
  AccountKind(
    'in-small-savings',
    Region.india,
    'Small savings schemes',
    AssetClass.bonds,
    'NSC, KVP, SCSS, Sukanya Samriddhi',
    words: ['nsc', 'kvp', 'scss', 'ssy', 'sukanya', 'post office'],
  ),
  AccountKind(
    'in-sgb',
    Region.india,
    'Sovereign gold bonds',
    AssetClass.metals,
    'SGBs from the RBI',
    words: ['sgb', 'sgbs', 'sovereign gold', 'gold bond'],
  ),
  // United Kingdom
  AccountKind(
    'uk-cash-isa',
    Region.uk,
    'Cash ISA',
    AssetClass.cash,
    'Tax-free savings',
  ),
  AccountKind(
    'uk-ss-isa',
    Region.uk,
    'Stocks and Shares ISA',
    AssetClass.stocks,
    'Tax-free investments',
    words: ['s&s isa', 'stocks isa', 'shares isa', 'isa'],
  ),
  AccountKind(
    'uk-lisa',
    Region.uk,
    'Lifetime ISA',
    AssetClass.stocks,
    'For a first home or retirement',
    words: ['lisa'],
  ),
  AccountKind(
    'uk-premium-bonds',
    Region.uk,
    'Premium Bonds',
    AssetClass.cash,
    'NS&I savings',
    words: ['premium bond', 'ns&i'],
  ),
  AccountKind(
    'uk-sipp',
    Region.uk,
    'SIPP',
    AssetClass.retirement,
    'Self-invested personal pension',
    words: ['self invested personal pension'],
  ),
  AccountKind(
    'uk-workplace-pension',
    Region.uk,
    'Workplace pension',
    AssetClass.retirement,
    'Pension through your employer',
    words: ['company pension'],
  ),
  AccountKind(
    'uk-gia',
    Region.uk,
    'General investment account',
    AssetClass.stocks,
    'Taxable investments',
    words: ['gia'],
  ),
  AccountKind(
    'uk-gilts',
    Region.uk,
    'Gilts',
    AssetClass.bonds,
    'UK government bonds',
    words: ['gilt'],
  ),
  // United States
  AccountKind(
    'us-401k',
    Region.us,
    '401(k)',
    AssetClass.retirement,
    'Workplace plan, traditional or Roth',
    words: ['401k', '403(b)', '403b'],
  ),
  AccountKind(
    'us-ira',
    Region.us,
    'Traditional IRA',
    AssetClass.retirement,
    'Individual retirement account',
    words: ['rollover ira', 'ira'],
  ),
  AccountKind(
    'us-roth-ira',
    Region.us,
    'Roth IRA',
    AssetClass.retirement,
    'After-tax retirement account',
    words: ['roth'],
  ),
  AccountKind(
    'us-brokerage',
    Region.us,
    'Brokerage account',
    AssetClass.stocks,
    'Taxable investments',
    words: ['brokerage'],
  ),
  AccountKind(
    'us-cd',
    Region.us,
    'Certificate of deposit',
    AssetClass.cash,
    'Bank CD',
    words: ['cd', 'cds'],
  ),
  AccountKind(
    'us-treasuries',
    Region.us,
    'Treasuries and I bonds',
    AssetClass.bonds,
    'US government bonds',
    words: ['treasury', 'treasuries', 'i bond', 'i bonds', 't-bill'],
  ),
  // Canada
  AccountKind(
    'ca-tfsa',
    Region.canada,
    'TFSA',
    AssetClass.stocks,
    'Tax-free savings account',
  ),
  AccountKind(
    'ca-rrsp',
    Region.canada,
    'RRSP',
    AssetClass.retirement,
    'Registered retirement savings plan',
    words: ['rrif'],
  ),
  AccountKind(
    'ca-gic',
    Region.canada,
    'GIC',
    AssetClass.cash,
    'Guaranteed investment certificate',
    words: ['gics'],
  ),
  // Australia
  AccountKind(
    'au-super',
    Region.australia,
    'Superannuation',
    AssetClass.retirement,
    'Your super fund',
    words: ['super'],
  ),
  AccountKind(
    'au-term-deposit',
    Region.australia,
    'Term deposit',
    AssetClass.cash,
    'Fixed-term bank deposit',
  ),
];

/// What a spreadsheet cell names: a broad type, and an account type when
/// the cell names one.
typedef ParsedType = ({AssetClass type, AccountKind? kind});

/// Reads a type written in a spreadsheet cell, such as "Stocks and funds",
/// "Fixed deposit (India)", "PPF", "Cash ISA" or "Home loan". Null when the
/// cell is empty or not recognised.
///
/// An account type's exact name matches in any country. Looser words, such
/// as "mutual fund" or "SIP", match only account types of the country
/// whose money [currency] is, so a dollar fund isn't read as an Indian one.
ParsedType? parseType(String text, {String? currency}) {
  final s = text.trim().toLowerCase();
  if (s.isEmpty) return null;

  for (final k in accountKinds) {
    if (s == k.id ||
        s == k.label.toLowerCase() ||
        s == k.fullLabel.toLowerCase()) {
      return (type: k.type, kind: k);
    }
  }
  for (final c in AssetClass.values) {
    if (s == c.id || s == c.label.toLowerCase()) return (type: c, kind: null);
  }

  final words = s
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toSet();
  // A single word must match a whole word; a phrase can be anywhere.
  bool has(String w) =>
      _oneWord.hasMatch(w) ? words.contains(w) : s.contains(w);
  bool any(List<String> list) => list.any(has);

  // Cards that hold money, before "card" is read as a credit card.
  if (any(['gift card', 'gift cards', 'gift voucher', 'voucher', 'vouchers'])) {
    return (type: AssetClass.otherAsset, kind: null);
  }
  if (any(['debit card', 'prepaid card', 'prepaid cards'])) {
    return (type: AssetClass.cash, kind: null);
  }

  // Debts first, so "home loan" is a mortgage and "car loan" is a loan,
  // not property or a vehicle.
  final AssetClass? debt = any(['mortgage', 'home loan', 'housing loan'])
      ? AssetClass.mortgage
      : any(['credit card', 'card', 'cards'])
      ? AssetClass.card
      : any(['loan', 'loans', 'emi', 'borrowed'])
      ? AssetClass.loan
      : any(['debt', 'debts', 'liability', 'liabilities', 'owed'])
      ? AssetClass.otherDebt
      : null;
  if (debt != null) return (type: debt, kind: null);

  for (final (k, w) in _kindNames(currency)) {
    if (has(w)) return (type: k.type, kind: k);
  }

  final type = _classFromWords(any);
  return type == null ? null : (type: type, kind: null);
}

final _oneWord = RegExp(r'^[a-z0-9]+$');

/// Account type names and words for [currency] (all countries when null),
/// longest first, so "cash isa" beats "isa" and "roth ira" beats "ira".
/// Built once per currency, as an import can read thousands of cells.
List<(AccountKind, String)> _kindNames(String? currency) =>
    _kindNamesCache.putIfAbsent(currency, () {
      final names = [
        for (final k in accountKinds)
          if (currency == null || k.region.currency == currency)
            for (final w in [k.label.toLowerCase(), ...k.words]) (k, w),
      ];
      _stableSort(names, (a, b) => b.$2.length.compareTo(a.$2.length));
      return List.unmodifiable(names);
    });

final _kindNamesCache = <String?, List<(AccountKind, String)>>{};

/// Reads only the broad type of a cell. See [parseType].
AssetClass? parseAssetClass(String text, {String? currency}) =>
    parseType(text, currency: currency)?.type;

AssetClass? _classFromWords(bool Function(List<String>) any) {
  if (any([
    'cash',
    'bank',
    'banks',
    'savings',
    'saving',
    'deposit',
    'deposits',
    'current',
    'checking',
    'wallet',
  ])) {
    return AssetClass.cash;
  }
  if (any(['retirement', 'pension', 'pensions', 'provident', 'annuity'])) {
    return AssetClass.retirement;
  }
  if (any(['bond', 'bonds', 'fixed income', 'debentures'])) {
    return AssetClass.bonds;
  }
  if (any([
    'stock',
    'stocks',
    'share',
    'shares',
    'equity',
    'equities',
    'fund',
    'funds',
    'etf',
    'etfs',
    'investment',
    'investments',
    'portfolio',
  ])) {
    return AssetClass.stocks;
  }
  if (any([
    'property',
    'properties',
    'real estate',
    'house',
    'home',
    'flat',
    'apartment',
    'land',
    'plot',
  ])) {
    return AssetClass.property;
  }
  if (any(['vehicle', 'vehicles', 'car', 'cars', 'bike', 'motorcycle'])) {
    return AssetClass.vehicles;
  }
  if (any(['crypto', 'cryptocurrency', 'bitcoin', 'btc', 'ethereum', 'eth'])) {
    return AssetClass.crypto;
  }
  if (any(['gold', 'silver', 'platinum', 'metal', 'metals', 'bullion'])) {
    return AssetClass.metals;
  }
  if (any(['other', 'others', 'misc', 'asset', 'assets'])) {
    return AssetClass.otherAsset;
  }
  return null;
}

/// A stable insertion sort; the lists here are short.
void _stableSort<T>(List<T> list, int Function(T, T) compare) {
  for (var i = 1; i < list.length; i++) {
    final x = list[i];
    var j = i - 1;
    while (j >= 0 && compare(list[j], x) > 0) {
      list[j + 1] = list[j];
      j--;
    }
    list[j + 1] = x;
  }
}
