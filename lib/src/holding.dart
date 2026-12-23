// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// How much of something the user holds, for types measured by more than
/// their value: gold by weight, shares and coins by count. The item's value
/// is still stored beside it, so every total reads the value alone.
library;

import 'asset_class.dart';
import 'money.dart';

/// How the amount of an item is entered.
enum AmountMode {
  /// The value in money, as for a bank balance or a house.
  value,

  /// A count of units times a price per unit, as for shares or coins.
  units,

  /// A weight times a price per unit of weight, as for gold.
  weight,
}

/// A unit a holding is counted or weighed in. To add one, add it at the
/// end; never change an existing id.
enum QuantityUnit {
  unit('units', 'unit', 'units', AmountMode.units),
  gram('g', 'g', 'grams', AmountMode.weight, grams: 1),
  kilogram('kg', 'kg', 'kilograms', AmountMode.weight, grams: 1000),
  troyOunce('ozt', 'oz t', 'troy ounces', AmountMode.weight, grams: 31.1034768),
  tola('tola', 'tola', 'tolas', AmountMode.weight, grams: 11.6638038);

  const QuantityUnit(this.id, this.short, this.label, this.mode, {this.grams});

  /// Stored in files, such as `g`.
  final String id;

  /// Written after a number, such as "10 g" or "2 oz t".
  final String short;

  /// Shown when picking, such as "grams".
  final String label;

  /// Counting or weighing.
  final AmountMode mode;

  /// Grams in one of this unit, for units of weight.
  final double? grams;

  static List<QuantityUnit> get weights => [
    for (final u in values)
      if (u.mode == AmountMode.weight) u,
  ];

  /// The unit stored as [id], or null if unknown (such as one from a newer
  /// version of the app).
  static QuantityUnit? fromId(String? id) {
    for (final u in values) {
      if (u.id == id) return u;
    }
    return null;
  }

  /// Reads a unit written in a spreadsheet cell, such as "g", "grams",
  /// "Tola", "oz" or "shares". Null when the cell isn't a unit Worthly
  /// knows. An empty cell is null too.
  static QuantityUnit? parse(String text) {
    final s = text.trim().toLowerCase().replaceAll('.', '');
    if (s.isEmpty) return null;
    for (final u in values) {
      if (s == u.id || s == u.short || s == u.label) return u;
    }
    return switch (s) {
      'gram' || 'gm' || 'gms' || 'gr' => gram,
      'kilogram' || 'kgs' || 'kilo' || 'kilos' => kilogram,
      'oz' ||
      'ozs' ||
      'ounce' ||
      'ounces' ||
      'troy ounce' ||
      'troy oz' ||
      'toz' => troyOunce,
      'tolas' || 'tole' || 'tolah' => tola,
      'unit' ||
      'share' ||
      'shares' ||
      'coin' ||
      'coins' ||
      'qty' ||
      'pcs' ||
      'pieces' => unit,
      _ => null,
    };
  }
}

/// The ways each type can be entered, the first being the one new items
/// start with. Cash, property, vehicles and debts are entered by value
/// only. Gold and other metals start with weight, and crypto with coins;
/// value stays possible for digital gold, gold funds or an exchange's total.
///
/// An account type, such as a Stocks and Shares ISA, a pension, PPF or a
/// 401(k), is entered by value only, whatever its broad type: it holds
/// many things, and its statement gives one balance. Sovereign gold bonds
/// are the one account type that is a single holding.
List<AmountMode> amountModes(AssetClass type, {AccountKind? kind}) {
  if (kind != null) {
    // Units of one gram of gold each, priced per unit.
    return kind.id == 'in-sgb'
        ? const [AmountMode.units, AmountMode.value]
        : const [AmountMode.value];
  }
  return switch (type) {
    AssetClass.metals => const [
      AmountMode.weight,
      AmountMode.units,
      AmountMode.value,
    ],
    AssetClass.crypto => const [AmountMode.units, AmountMode.value],
    AssetClass.stocks ||
    AssetClass.bonds ||
    AssetClass.retirement => const [AmountMode.value, AmountMode.units],
    AssetClass.otherAsset => const [
      AmountMode.value,
      AmountMode.units,
      AmountMode.weight,
    ],
    _ => const [AmountMode.value],
  };
}

/// What a count of units is called for [type], such as "coins" for crypto.
String unitNoun(AssetClass type) => switch (type) {
  AssetClass.crypto => 'coins',
  AssetClass.stocks => 'units or shares',
  _ => 'units',
};

/// Names a mode for [type], as in the "Enter as" choice.
String modeLabel(AmountMode mode, AssetClass type) => switch (mode) {
  AmountMode.value => 'Value',
  AmountMode.weight => 'Weight × price',
  AmountMode.units => switch (type) {
    AssetClass.crypto => 'Coins × price',
    _ => 'Units × price',
  },
};

/// [quantity] with its unit, such as "20 g", "1.5 tolas", "0.25 coins" or
/// "1,200 units". Up to six decimals, grouped like money.
String formatQuantity(
  double quantity,
  QuantityUnit unit,
  AssetClass type, {
  bool indian = false,
}) {
  final plain = formatPlain(quantity);
  final dot = plain.indexOf('.');
  final whole = dot < 0 ? plain : plain.substring(0, dot);
  final number =
      groupDigits(whole, indian: indian) +
      (dot < 0 ? '' : plain.substring(dot));
  if (unit != QuantityUnit.unit) {
    final one = quantity == 1;
    final word = switch (unit) {
      QuantityUnit.tola => one ? 'tola' : 'tolas',
      _ => unit.short,
    };
    return '$number $word';
  }
  final noun = switch (type) {
    AssetClass.crypto => quantity == 1 ? 'coin' : 'coins',
    _ => quantity == 1 ? 'unit' : 'units',
  };
  return '$number $noun';
}

/// A quantity held and the price of one unit of it, in the item's currency.
class Holding {
  const Holding({
    required this.quantity,
    required this.unit,
    required this.price,
  });

  /// Zero or more.
  final double quantity;
  final QuantityUnit unit;

  /// The price of one [unit], zero or more.
  final double price;

  AmountMode get mode => unit.mode;

  /// What the holding is worth: [quantity] times [price].
  double get value => quantity * price;

  Map<String, dynamic> toJson() => {
    'quantity': quantity,
    'unit': unit.id,
    'price': price,
  };

  /// Null when [j] isn't a holding as Worthly writes it, or its unit is
  /// unknown, so the item keeps its value and nothing else is lost.
  static Holding? fromJson(Object? j) {
    if (j is! Map) return null;
    final q = j['quantity'];
    final p = j['price'];
    final unit = QuantityUnit.fromId(j['unit'] as String?);
    if (q is! num || p is! num || unit == null) return null;
    final quantity = q.toDouble();
    final price = p.toDouble();
    if (!quantity.isFinite || !price.isFinite || quantity < 0 || price < 0) {
      return null;
    }
    if (!(quantity * price).isFinite) return null;
    return Holding(quantity: quantity, unit: unit, price: price);
  }

  @override
  bool operator ==(Object other) =>
      other is Holding &&
      other.quantity == quantity &&
      other.unit == unit &&
      other.price == price;

  @override
  int get hashCode => Object.hash(quantity, unit, price);
}
