// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// The currencies the app offers: those the rate source (Frankfurter,
/// European Central Bank reference rates) publishes, major ones first.
library;

class Currency {
  const Currency(this.code, this.name, this.symbol, {this.decimals = 2});

  final String code;
  final String name;

  /// Shown before amounts. Empty means the code is shown instead.
  final String symbol;

  /// Usual number of decimal places.
  final int decimals;
}

const currencies = <Currency>[
  Currency('USD', 'US dollar', r'$'),
  Currency('EUR', 'Euro', '€'),
  Currency('GBP', 'British pound', '£'),
  Currency('INR', 'Indian rupee', '₹'),
  Currency('JPY', 'Japanese yen', '¥', decimals: 0),
  Currency('CNY', 'Chinese yuan', 'CN¥'),
  Currency('CHF', 'Swiss franc', ''),
  Currency('CAD', 'Canadian dollar', r'CA$'),
  Currency('AUD', 'Australian dollar', r'A$'),
  Currency('HKD', 'Hong Kong dollar', r'HK$'),
  Currency('SGD', 'Singapore dollar', r'S$'),
  Currency('NZD', 'New Zealand dollar', r'NZ$'),
  Currency('SEK', 'Swedish krona', ''),
  Currency('NOK', 'Norwegian krone', ''),
  Currency('DKK', 'Danish krone', ''),
  Currency('ZAR', 'South African rand', ''),
  Currency('BRL', 'Brazilian real', r'R$'),
  Currency('MXN', 'Mexican peso', r'MX$'),
  Currency('KRW', 'South Korean won', '₩', decimals: 0),
  Currency('PLN', 'Polish złoty', ''),
  Currency('CZK', 'Czech koruna', ''),
  Currency('HUF', 'Hungarian forint', '', decimals: 0),
  Currency('IDR', 'Indonesian rupiah', '', decimals: 0),
  Currency('ILS', 'Israeli new shekel', '₪'),
  Currency('ISK', 'Icelandic króna', '', decimals: 0),
  Currency('MYR', 'Malaysian ringgit', ''),
  Currency('PHP', 'Philippine peso', '₱'),
  Currency('RON', 'Romanian leu', ''),
  Currency('THB', 'Thai baht', '฿'),
  Currency('TRY', 'Turkish lira', '₺'),
];

final Map<String, Currency> currencyByCode = {
  for (final c in currencies) c.code: c,
};

Currency currencyOf(String code) =>
    currencyByCode[code] ?? Currency(code, code, '');

/// The currency's name as it reads in the middle of a sentence, such as
/// "the euro", "the US dollar" or "the Indian rupee". Only a name that is a
/// single ordinary word starts with a small letter; names led by a country
/// or a people keep their capitals.
String currencyNameInSentence(String code) {
  final n = currencyOf(code).name;
  final rest = n.substring(1);
  if (n.length > 1 && !n.contains(' ') && rest == rest.toLowerCase()) {
    return '${n[0].toLowerCase()}$rest';
  }
  return n;
}

/// Currency names in plain words, for the Breakdown screen.
String currencyPlural(String code) => switch (code) {
  'USD' || 'CAD' || 'AUD' || 'HKD' || 'SGD' || 'NZD' => 'dollars',
  'EUR' => 'euros',
  'GBP' => 'pounds',
  'INR' => 'rupees',
  'JPY' => 'yen',
  'CNY' => 'yuan',
  'CHF' => 'francs',
  _ => code,
};
