// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../calc.dart';
import '../currencies.dart';
import '../live_prices.dart';
import '../model.dart';
import '../money.dart';
import '../rates.dart';
import '../savings.dart';
import 'live_price_ui.dart';
import 'theme.dart';
import 'widgets.dart';

/// One editable item row.
class _Row {
  _Row({
    String name = '',
    String value = '',
    String quantity = '',
    String price = '',
    this.currency = 'USD',
    this.type = AssetClass.otherAsset,
    this.kind,
    this.mode = AmountMode.value,
    this.unit = QuantityUnit.gram,
    this.live,
  }) : name = TextEditingController(text: name),
       value = TextEditingController(text: value),
       quantity = TextEditingController(text: quantity),
       price = TextEditingController(text: price);

  factory _Row.from(Item i) => _Row(
    name: i.name,
    value: formatPlain(i.value),
    quantity: switch (i.holding) {
      final h? => formatPlain(h.quantity),
      null => '',
    },
    price: switch (i.holding) {
      final h? => formatPlain(h.price),
      null => '',
    },
    currency: i.currency,
    type: i.type,
    kind: i.kind,
    mode: i.mode,
    unit: i.holding?.unit ?? QuantityUnit.gram,
    live: i.live,
  );

  final key = UniqueKey();
  final TextEditingController name;
  final TextEditingController value;

  /// The weight or count, for an item entered that way.
  final TextEditingController quantity;

  /// The price of one unit of [quantity], in [currency].
  final TextEditingController price;

  /// The value field, so Next on the keyboard can move from row to row.
  final valueFocus = FocusNode();
  final quantityFocus = FocusNode();
  final priceFocus = FocusNode();

  /// The name field on computers, to move to it when the name is missing.
  final nameFocus = FocusNode();
  String currency;
  AssetClass type;
  AccountKind? kind;

  /// How the amount is typed: as a value, or as a quantity and a price.
  AmountMode mode;

  /// The unit of weight, for [AmountMode.weight]. A count always uses
  /// [QuantityUnit.unit].
  QuantityUnit unit;

  /// Where the price is fetched from, if the user linked one. Kept while
  /// the row is changed, and used only while it fits how the amount is
  /// entered.
  PriceLink? live;

  /// What the last fetch of the live price said: the day and source, or
  /// why it failed.
  String? liveNote;
  bool liveFailed = false;

  /// [live] when it fits how the row is entered now.
  PriceLink? get liveLink {
    final l = live;
    if (l == null || !byQuantity || !l.fits(quantityUnit, currency)) {
      return null;
    }
    return l;
  }

  bool get owed => type.owed;
  String get typeLabel => kind?.label ?? type.label;

  /// The ways this row's type can be entered.
  List<AmountMode> get modes => amountModes(type, kind: kind);

  /// The unit the quantity is in.
  QuantityUnit get quantityUnit =>
      mode == AmountMode.units ? QuantityUnit.unit : unit;

  bool get byQuantity => mode != AmountMode.value;

  /// The fields that take the amount, in the order Next moves through.
  List<FocusNode> get amountFocus =>
      byQuantity ? [quantityFocus, priceFocus] : [valueFocus];

  bool get _numbersEmpty => byQuantity
      ? quantity.text.trim().isEmpty && price.text.trim().isEmpty
      : value.text.trim().isEmpty;

  bool get blank => name.text.trim().isEmpty && _numbersEmpty;

  double? get quantityAmount => parseAmount(quantity.text);
  double? get priceAmount => parseAmount(price.text);

  /// The value: typed, or the quantity times the price. Null until both
  /// are typed.
  double? get amount {
    if (!byQuantity) return parseAmount(value.text);
    final q = quantityAmount;
    final p = priceAmount;
    if (q == null || p == null) return null;
    final v = q * p;
    return v.isFinite ? v : null;
  }

  Holding? get holding {
    final q = quantityAmount;
    final p = priceAmount;
    if (!byQuantity || q == null || p == null || q < 0 || p < 0) return null;
    return Holding(quantity: q, unit: quantityUnit, price: p);
  }

  Item? toItem() {
    final v = amount;
    if (name.text.trim().isEmpty || v == null || v < 0) return null;
    return Item(
      name: name.text.trim(),
      currency: currency,
      value: v,
      type: type,
      kind: kind,
      holding: holding,
      live: holding == null ? null : liveLink,
    );
  }

  /// Switches how the amount is typed. Going to a value keeps what the
  /// quantity and price come to, so nothing typed is lost.
  void setMode(AmountMode m) {
    if (m == mode) return;
    if (m == AmountMode.value) {
      if (amount case final v?) value.text = formatPlain(v);
    } else if (m == AmountMode.weight && unit.mode != AmountMode.weight) {
      unit = QuantityUnit.gram;
    }
    mode = m;
  }

  /// Sets the type. A row with no numbers typed yet starts with the type's
  /// own way of entering, such as weight for gold. Otherwise the way stays,
  /// unless the new type can't be entered so.
  void setType(AssetClass t, AccountKind? k) {
    type = t;
    kind = k;
    final allowed = modes;
    if (_numbersEmpty || !allowed.contains(mode)) setMode(allowed.first);
  }

  String get itemKey => '${name.text.trim().toLowerCase()}|$currency';

  void dispose() {
    name.dispose();
    value.dispose();
    quantity.dispose();
    price.dispose();
    valueFocus.dispose();
    quantityFocus.dispose();
    priceFocus.dispose();
    nameFocus.dispose();
  }

  /// The item's name for screen readers, such as "Value of HDFC PPF".
  String get spokenName {
    final n = name.text.trim();
    return n.isEmpty ? 'unnamed item' : n;
  }
}

/// What the quantity field is called for [r], such as "Weight" or "Coins".
String _quantityLabel(_Row r) => r.mode == AmountMode.weight
    ? 'Weight'
    : switch (r.type) {
        AssetClass.crypto => 'Coins',
        _ => 'Units',
      };

/// What the price field is called for [r], such as "Price per g".
String _priceLabel(_Row r) => 'Price per ${_perUnit(r)}';

/// Digits and one decimal separator only, for amounts that can't be
/// negative.
final _amountChars = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'));

/// The choice of value, weight or units, for [r]'s type.
Widget _modeInput(
  _Row r, {
  required ValueChanged<AmountMode> onChanged,
  bool dense = false,
}) {
  final name = r.name.text.trim();
  return Semantics(
    label: name.isEmpty ? 'Enter as' : 'Enter $name as',
    child: DropdownButtonFormField<AmountMode>(
      // A new key when the choices change, as the field keeps its own
      // value.
      key: ValueKey(('mode', r.key, r.mode, r.modes.length)),
      isExpanded: true,
      initialValue: r.mode,
      decoration: InputDecoration(
        isDense: dense,
        labelText: dense ? null : 'Enter as',
      ),
      items: [
        for (final m in r.modes)
          DropdownMenuItem(
            value: m,
            child: Text(modeLabel(m, r.type), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (m) {
        if (m != null) onChanged(m);
      },
    ),
  );
}

/// The unit of weight: grams, kilograms, troy ounces or tolas.
Widget _unitInput(
  _Row r, {
  required VoidCallback onChanged,
  bool dense = false,
}) {
  final name = r.name.text.trim();
  return Semantics(
    label: name.isEmpty ? 'Unit of weight' : 'Unit of weight of $name',
    child: DropdownButtonFormField<QuantityUnit>(
      key: ValueKey(('unit', r.key, r.unit)),
      isExpanded: true,
      initialValue: r.unit,
      decoration: InputDecoration(
        isDense: dense,
        labelText: dense ? null : 'Unit',
      ),
      items: [
        for (final u in QuantityUnit.weights)
          DropdownMenuItem(
            value: u,
            child: Text(u.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (u) {
        if (u == null) return;
        r.unit = u;
        onChanged();
      },
    ),
  );
}

/// One unit of [r]'s quantity, as in "per g" or "per coin".
String _perUnit(_Row r) => r.mode == AmountMode.weight
    ? r.unit.short
    : r.type == AssetClass.crypto
    ? 'coin'
    : 'unit';

Widget _quantityInput(
  _Row r, {
  required bool hidden,
  required VoidCallback onChanged,
  VoidCallback? onSubmitted,
  TextInputAction? action,
  bool dense = false,
}) => Semantics(
  label: '${_quantityLabel(r)} of ${r.spokenName}',
  child: TextField(
    controller: r.quantity,
    focusNode: r.quantityFocus,
    obscureText: hidden,
    textAlign: dense ? TextAlign.right : TextAlign.start,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: action,
    inputFormatters: [_amountChars],
    decoration: InputDecoration(
      isDense: dense,
      hintText: dense ? _quantityLabel(r) : '0',
      labelText: dense ? null : _quantityLabel(r),
      // On computers the unit's own field is beside it.
      suffixText: r.mode == AmountMode.weight && !dense ? r.unit.short : null,
    ),
    onChanged: (_) => onChanged(),
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
  ),
);

Widget _priceInput(
  _Row r, {
  required bool hidden,
  required VoidCallback onChanged,
  VoidCallback? onSubmitted,
  TextInputAction? action,
  bool dense = false,
}) => Semantics(
  label: '${_priceLabel(r)} of ${r.spokenName}',
  child: TextField(
    controller: r.price,
    focusNode: r.priceFocus,
    obscureText: hidden,
    textAlign: dense ? TextAlign.right : TextAlign.start,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: action,
    inputFormatters: [_amountChars],
    decoration: InputDecoration(
      isDense: dense,
      hintText: dense ? _priceLabel(r) : '0',
      labelText: dense ? null : _priceLabel(r),
      prefixText: '${currencyOf(r.currency).symbol} ',
      suffixText: '/${_perUnit(r)}',
    ),
    onChanged: (_) => onChanged(),
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
  ),
);

enum _RateStatus { loading, ready, failed }

/// New entry and Edit entry.
class EntryPage extends StatefulWidget {
  const EntryPage({super.key, this.existing});
  final Entry? existing;

  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  late AppState state;
  late DateTime date;
  late Rates rates;
  var status = _RateStatus.ready;
  final rows = <_Row>[];
  String? error;
  bool saving = false;
  bool _started = false;

  /// Money added since the previous entry, which is optional.
  final _added = TextEditingController();
  final _addedFocus = FocusNode();
  late String _addedCurrency;

  /// What the entry held when the screen opened, to tell whether anything
  /// was changed since. Rates fetched for a new entry don't count; rates
  /// the user typed do.
  late String _opened;
  bool _ratesTyped = false;

  /// True while live prices are being fetched.
  bool _pricing = false;

  /// What the last fetch of live prices came to, for the bar above the
  /// items.
  String? _priceSummary;

  bool get editing => widget.existing != null;

  /// Whether items show as a table, as on computers, or as rows with the
  /// name above, as on phones.
  /// The table needs about 900 px at normal text size, and more as text
  /// grows. Below that, each item is a row like on a phone.
  bool _table(BuildContext context) =>
      isWide(context) &&
      MediaQuery.sizeOf(context).width >= 900 * textFactor(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    state = AppScope.read(context);
    final e = widget.existing;
    _addedCurrency = e?.added?.currency ?? state.home;
    if (e?.added case final a?) _added.text = formatPlain(a.amount);
    if (e != null) {
      date = e.date;
      rates = e.rates;
      rows.addAll(e.items.map(_Row.from));
    } else {
      date = state.today;
      rates = Rates(base: state.home);
      final prev = state.entryBefore(date) ?? state.latest;
      if (prev != null) {
        rows.addAll(prev.items.map(_Row.from));
      } else {
        rows.add(_Row(currency: state.home));
      }
      unawaited(_fetch());
      if (_autoPrices) unawaited(_fetchPrices(auto: true));
    }
    _opened = _snapshot();
  }

  /// New entries fetch live prices for linked items when the setting is
  /// on.
  bool get _autoPrices =>
      state.livePricesAvailable &&
      state.settings.livePrices &&
      _linked.isNotEmpty;

  List<_Row> get _linked => [
    for (final r in rows)
      if (r.liveLink != null) r,
  ];

  /// Fills the price of each linked row, or of [only], with the day's live
  /// price. A price that can't be fetched is left as it is, with the
  /// reason under it. Prices fetched for a new entry, like its rates, don't
  /// count as a change the user made.
  Future<void> _fetchPrices({List<_Row>? only, bool auto = false}) async {
    final targets = only ?? _linked;
    if (targets.isEmpty || _pricing) return;
    setState(() => _pricing = true);
    final results = await state.fetchPrices(date, [
      for (final r in targets)
        PriceRequest(r.liveLink!, r.quantityUnit, r.currency),
    ]);
    if (!mounted) return;
    final untouched = _snapshot() == _opened;
    var found = 0;
    setState(() {
      _pricing = false;
      for (var i = 0; i < targets.length; i++) {
        final r = targets[i];
        final res = results[i];
        if (!rows.contains(r)) continue;
        if (res.ok) {
          found++;
          r.price.text = formatPlain(res.price!);
          r.liveFailed = false;
          r.liveNote =
              'Live price for ${formatDate(res.on ?? date)}, from ${res.source}';
        } else {
          r.liveFailed = true;
          r.liveNote = res.problem;
        }
      }
      final failed = targets.length - found;
      _priceSummary = failed == 0
          ? 'Live prices filled for $found ${found == 1 ? 'item' : 'items'}.'
          : found == 0
          ? 'Could not fetch live prices. The prices from before are kept.'
          : 'Live prices filled for $found of ${targets.length} items. The rest keep the prices from before.';
      if (auto && untouched) _opened = _snapshot();
    });
    announce(context, _priceSummary!);
  }

  /// Asks where [r]'s price comes from, and fetches it when linked.
  Future<void> _chooseLive(_Row r) async {
    if (await _pickLivePrice(context, state, r) && mounted) {
      setState(() {});
      if (r.liveLink != null) unawaited(_fetchPrices(only: [r]));
    }
  }

  String _snapshot() => [
    date.toIso8601String(),
    _added.text.trim(),
    _addedCurrency,
    for (final r in rows) ...[
      r.name.text,
      r.value.text,
      r.quantity.text,
      r.price.text,
      r.mode.name,
      r.unit.id,
      r.currency,
      r.type.name,
      r.kind?.id ?? '',
      jsonEncode(r.live?.toJson()),
    ],
  ].join('\u0000');

  bool get changed => _ratesTyped || _snapshot() != _opened;

  /// Back, the back gesture and Cancel come here when something changed.
  Future<void> _confirmLeave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(editing ? 'Discard your changes?' : 'Discard this entry?'),
        content: Text(
          editing
              ? 'Your changes to the entry for ${formatDate(date)} will be lost.'
              : 'The values you typed for ${formatDate(date)} will be lost.',
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    for (final r in rows) {
      r.dispose();
    }
    _added.dispose();
    _addedFocus.dispose();
    super.dispose();
  }

  Entry? get previous {
    final before = state.entryBefore(date);
    if (before == null || before.id == widget.existing?.id) return before;
    return before;
  }

  Future<void> _fetch() async {
    setState(() => status = _RateStatus.loading);
    try {
      final fetched = await state.fetchRates(date);
      if (!mounted) return;
      setState(() {
        rates = fetched;
        status = _RateStatus.ready;
      });
    } on RateException {
      if (!mounted) return;
      setState(() => status = _RateStatus.failed);
    }
  }

  List<Item> get items => [for (final r in rows) ?r.toItem()];

  Set<String> get usedCurrencies => {
    for (final r in rows) r.currency,
    if (_addedAmount != null) _addedCurrency,
  };

  /// The money added typed, or null when the field is empty or isn't a
  /// number. A minus sign may only come first.
  double? get _addedAmount {
    final t = _added.text.trim();
    if (t.isEmpty || t.substring(1).contains(RegExp('[-$minus]'))) return null;
    return parseAmount(t);
  }

  Set<String> get missing => {
    for (final c in usedCurrencies)
      if (!rates.has(c) || !rates.has(state.home)) c,
  }..remove(state.home);

  Entry _draft() => Entry(
    id: widget.existing?.id ?? newId(),
    date: date,
    rates: rates,
    items: items,
    added: switch (_addedAmount) {
      final v? => MoneyAdded(v, _addedCurrency),
      null => null,
    },
  );

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(1970),
      lastDate: state.today,
      helpText: 'Date of this entry',
    );
    if (picked == null || dateOnly(picked) == date) return;
    setState(() => date = dateOnly(picked));
    if (!editing) {
      unawaited(_fetch());
      if (_autoPrices) unawaited(_fetchPrices(auto: true));
    }
  }

  void _remove(_Row r) {
    final i = rows.indexOf(r);
    setState(() => rows.removeAt(i));
    final name = r.name.text.trim();
    showSnack(
      context,
      name.isEmpty ? 'Removed the item' : 'Removed “$name”',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (mounted) setState(() => rows.insert(i.clamp(0, rows.length), r));
        },
      ),
    );
  }

  Future<void> _addOrEditOnPhone([_Row? row]) async {
    final r = row ?? _Row(currency: state.home);
    final linkedBefore = r.liveLink;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AppScope(
        state: state,
        child: _ItemSheet(
          row: r,
          isNew: row == null,
          currencies: _heldCurrencies,
        ),
      ),
    );
    if (saved == true && row == null) rows.add(r);
    if (saved == null && row == null) r.dispose();
    setState(() {});
    if (saved == true && r.liveLink != null && r.liveLink != linkedBefore) {
      unawaited(_fetchPrices(only: [r]));
    }
  }

  Future<void> _editRates() async {
    await showDialog<void>(
      context: context,
      builder: (_) => AppScope(
        state: state,
        child: _RatesDialog(
          rates: rates,
          home: state.home,
          currencies: usedCurrencies,
          onChanged: (r) => setState(() {
            rates = r;
            _ratesTyped = true;
          }),
          onFetch: () async {
            await _fetch();
            return rates;
          },
        ),
      ),
    );
  }

  /// Shows [message] under the items, reads it out and moves to the field
  /// to fix, when there is one on screen.
  void _fail(String message, [FocusNode? field]) {
    setState(() => error = message);
    announce(context, message);
    field?.requestFocus();
  }

  Future<void> _save() async {
    final wide = _table(context);
    for (final r in rows) {
      if (r.blank) continue;
      if (r.name.text.trim().isEmpty) {
        _fail('Give each item a name.', wide ? r.nameFocus : null);
        return;
      }
      final n = r.name.text.trim();
      if (r.byQuantity && r.quantityAmount == null) {
        _fail(
          r.mode == AmountMode.weight
              ? 'Enter the weight of “$n”.'
              : 'Enter how many ${unitNoun(r.type)} of “$n” you hold.',
          r.quantityFocus,
        );
        return;
      }
      if (r.byQuantity && r.priceAmount == null) {
        _fail(
          'Enter the ${_priceLabel(r).toLowerCase()} of “$n”.',
          r.priceFocus,
        );
        return;
      }
      final v = r.amount;
      if (v == null) {
        _fail(
          r.byQuantity
              ? 'The ${_quantityLabel(r).toLowerCase()} or price of “$n” is too large.'
              : 'Enter a value for “$n”.',
          r.byQuantity ? r.quantityFocus : r.valueFocus,
        );
        return;
      }
      if (v < 0) {
        _fail(
          'Enter “${r.name.text.trim()}” as a positive amount, and pick a type under “You owe” for a debt.',
          r.valueFocus,
        );
        return;
      }
    }
    if (_added.text.trim().isNotEmpty && _addedAmount == null) {
      _fail(
        'Enter the money added as a number, such as 5000, or −2000 for money taken out. Or leave it empty.',
        _addedFocus,
      );
      return;
    }
    final keys = <String>{};
    for (final r in rows.where((r) => !r.blank)) {
      if (!keys.add(r.itemKey)) {
        _fail(
          '“${r.name.text.trim()}” is listed twice in ${r.currency}. Give each item its own name.',
          wide ? r.nameFocus : null,
        );
        return;
      }
    }
    setState(() {
      error = null;
      saving = true;
    });
    final err = await state.saveEntry(_draft());
    if (!mounted) return;
    setState(() => saving = false);
    if (err != null) {
      _fail(err);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(
          'The entry for ${formatDate(date)} and its rates will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await state.deleteEntry(widget.existing!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    AppScope.of(context); // rebuild when amounts are hidden or shown
    final wide = _table(context);
    final miss = missing;
    return PopScope(
      canPop: !changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: _scaffold(context, wide, miss),
    );
  }

  Widget _scaffold(BuildContext context, bool wide, Set<String> miss) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit entry' : 'New entry'),
        actions: [
          const HideButton(),
          // With large text on a narrow screen the words would push the
          // title out, so it becomes an icon with the same name.
          if (editing && textFactor(context) > 1.3 && !wide)
            IconButton(
              onPressed: _delete,
              tooltip: 'Delete entry',
              color: Theme.of(context).colorScheme.error,
              icon: const Icon(Icons.delete_outline),
            )
          else if (editing)
            TextButton(
              onPressed: _delete,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Delete entry'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageBody(
        maxWidth: 1100,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Date', style: TextStyle(color: c.muted)),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text(formatDate(date)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _rateBar(miss),
          if (state.livePricesAvailable && _linked.isNotEmpty) ...[
            const SizedBox(height: 8),
            _priceBar(),
          ],
          if (editing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Changing this entry also updates the chart and the change shown for later entries.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          const SectionTitle('Items'),
          if (wide) _wideTable() else _phoneList(),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: wide
                  ? () => setState(() => rows.add(_Row(currency: state.home)))
                  : _addOrEditOnPhone,
              icon: const Icon(Icons.add),
              label: const Text('Add item'),
            ),
          ),
          if (previous != null || _added.text.trim().isNotEmpty) _moneyAdded(),
          const SizedBox(height: 16),
          _totalBox(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          const SizedBox(height: 16),
          if (miss.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Without rates, the entry is saved but left off the chart.',
                style: TextStyle(color: c.warning),
              ),
            ),
          // Wraps onto two lines when the text is large.
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving || status == _RateStatus.loading || _pricing
                    ? null
                    : _save,
                child: Text(
                  miss.isNotEmpty
                      ? 'Save, add rates later'
                      : editing
                      ? 'Save changes'
                      : 'Save entry',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rateBar(Set<String> miss) {
    final c = context.colors;
    final home = state.home;
    if (status == _RateStatus.loading) {
      return Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Text(
            'Fetching rates for ${formatDate(date)}…',
            style: TextStyle(color: c.muted),
          ),
        ],
      );
    }
    final others = usedCurrencies.where((x) => x != home).toList()..sort();
    if (status == _RateStatus.failed && miss.isNotEmpty) {
      return Material(
        color: c.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              Icon(Icons.cloud_off, color: c.warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Could not fetch rates. Type them, or try again.'),
              ),
              TextButton(
                onPressed: _editRates,
                child: const Text('Type rates'),
              ),
              TextButton(onPressed: _fetch, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    final parts = <String>[
      for (final code in others)
        if (rates.price(code, home) case final p?)
          '${formatMoney(1, code, decimals: 0)} = ${formatMoney(p, home, decimals: p < 10 ? 4 : 2, fixed: true, indian: state.indian)}',
    ];
    final when = rates.manual
        ? 'typed by you'
        : rates.publishedOn == null
        ? null
        : 'published ${formatDate(rates.publishedOn!)}';
    final text = others.isEmpty
        ? 'All items are in $home, so no rates are needed.'
        : 'Rates for ${others.length} ${others.length == 1 ? 'currency' : 'currencies'}'
              '${parts.isEmpty ? '' : ' · ${parts.join(' · ')}'}'
              '${when == null ? '' : ' · $when'}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(text, style: TextStyle(color: c.muted, fontSize: 13)),
            ),
            if (others.isNotEmpty)
              TextButton(
                onPressed: _editRates,
                child: const Text('Edit rates'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _priceBar() {
    final c = context.colors;
    final n = _linked.length;
    final text = _pricing
        ? 'Fetching live prices for ${formatDate(date)}…'
        : _priceSummary ??
              '$n ${n == 1 ? 'item has' : 'items have'} a live price. '
                  '${editing ? 'Update to fetch the price for ${formatDate(date)}.' : 'Fetching them is off in Settings.'}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(
          children: [
            if (_pricing) ...[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(text, style: TextStyle(color: c.muted, fontSize: 13)),
            ),
            TextButton(
              onPressed: _pricing ? null : _fetchPrices,
              child: const Text('Update prices'),
            ),
          ],
        ),
      ),
    );
  }

  /// The button that links [r]'s price, and what the last fetch said.
  Widget _liveLine(_Row r, {bool wrap = false}) {
    if (!state.livePricesAvailable ||
        liveKinds(r.type, r.kind, r.mode, r.currency).isEmpty) {
      return const SizedBox.shrink();
    }
    final c = context.colors;
    final link = r.liveLink;
    final button = TextButton.icon(
      onPressed: () => _chooseLive(r),
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: const Icon(Icons.sell_outlined, size: 16),
      label: Text(
        link == null ? 'Use a live price' : link.label,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final note = r.liveNote == null || link == null
        ? null
        : Text(
            r.liveNote!,
            style: TextStyle(
              color: r.liveFailed ? c.warning : c.muted,
              fontSize: 12,
            ),
          );
    if (wrap) {
      return Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [button, ?note],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        button,
        if (note != null)
          Padding(padding: const EdgeInsets.only(left: 8), child: note),
      ],
    );
  }

  Item? _previousOf(_Row r) {
    final p = previous;
    if (p == null) return null;
    for (final i in p.items) {
      if (i.key == r.itemKey) return i;
    }
    return null;
  }

  Widget _wideTable() {
    final c = context.colors;
    final fmt = Fmt(state);
    final head = TextStyle(
      color: c.muted,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    // The fixed columns grow with the text, so a currency code still fits.
    final grow = textFactor(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(flex: 4, child: Text('Item', style: head)),
                SizedBox(
                  width: 110 * grow,
                  child: Text('Currency', style: head),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Previous',
                    style: head,
                    textAlign: TextAlign.right,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: Text('New value', style: head)),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Change',
                    style: head,
                    textAlign: TextAlign.right,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: Text('Type', style: head)),
                Expanded(
                  flex: 2,
                  child: Text(
                    'In ${state.home}',
                    style: head,
                    textAlign: TextAlign.right,
                  ),
                ),
                const SizedBox(width: 40),
              ],
            ),
            const Divider(),
            for (final r in rows)
              Padding(
                key: r.key,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Semantics(
                            label: 'Name of item ${rows.indexOf(r) + 1}',
                            child: TextField(
                              controller: r.name,
                              focusNode: r.nameFocus,
                              decoration: const InputDecoration(
                                hintText: 'Name',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 102 * grow,
                          child: Semantics(
                            label: 'Currency of ${r.spokenName}',
                            child: CurrencyField(
                              value: r.currency,
                              dense: true,
                              onChanged: (v) => setState(() => r.currency = v),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: AmountText(
                            switch (_previousOf(r)) {
                              final p? => fmt.money(p.value, p.currency),
                              null => '–',
                            },
                            textAlign: TextAlign.right,
                            style: TextStyle(color: c.muted),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: r.byQuantity
                              // Worked out from the weight or units and the
                              // price, typed on the line below.
                              ? AmountText(switch (r.amount) {
                                  final v? => fmt.money(v, r.currency),
                                  null => '–',
                                })
                              : Semantics(
                                  label: 'Value of ${r.spokenName}',
                                  child: TextField(
                                    controller: r.value,
                                    focusNode: r.valueFocus,
                                    obscureText: state.hidden,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    inputFormatters: [_amountChars],
                                    decoration: InputDecoration(
                                      hintText: '0',
                                      suffixIcon: r.modes.length > 1
                                          ? _modeMenu(r)
                                          : null,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _itemChange(r),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TypeField(
                            type: r.type,
                            kind: r.kind,
                            currencies: [r.currency, ..._heldCurrencies],
                            dense: true,
                            semanticLabel: _typeLabel(r),
                            onChanged: (t, k) =>
                                setState(() => r.setType(t, k)),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: AmountText(
                            _inHome(r),
                            textAlign: TextAlign.right,
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: IconButton(
                            tooltip: 'Remove ${r.spokenName}',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => _remove(r),
                          ),
                        ),
                      ],
                    ),
                    if (r.byQuantity) _wideHolding(r),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// On computers, the line under an item whose type can be entered in
  /// more than one way: how it's entered and, for a weight or a count, the
  /// quantity, its unit and the price of one unit.
  Widget _wideHolding(_Row r) {
    final c = context.colors;
    final grow = textFactor(context);
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Enter as', style: TextStyle(color: c.muted, fontSize: 13)),
          SizedBox(width: 200 * grow, child: _modeField(r, dense: true)),
          if (r.byQuantity) ...[
            SizedBox(width: 130 * grow, child: _quantityField(r)),
            if (r.mode == AmountMode.weight)
              SizedBox(width: 140 * grow, child: _unitField(r, dense: true)),
            Text('×', style: TextStyle(color: c.muted)),
            SizedBox(width: 170 * grow, child: _priceField(r)),
            _liveLine(r, wrap: true),
          ],
        ],
      ),
    );
  }

  /// On computers, a small menu in the value field to enter the item by
  /// weight or units instead.
  Widget _modeMenu(_Row r) {
    final name = r.name.text.trim();
    return PopupMenuButton<AmountMode>(
      tooltip: name.isEmpty ? 'Enter as' : 'Enter $name as',
      icon: const Icon(Icons.scale_outlined, size: 18),
      initialValue: r.mode,
      onSelected: (m) {
        setState(() => r.setMode(m));
        r.amountFocus.first.requestFocus();
      },
      itemBuilder: (_) => [
        for (final m in r.modes)
          CheckedPopupMenuItem(
            value: m,
            checked: m == r.mode,
            child: Text(modeLabel(m, r.type)),
          ),
      ],
    );
  }

  Widget _modeField(_Row r, {bool dense = false}) => _modeInput(
    r,
    dense: dense,
    onChanged: (m) => setState(() => r.setMode(m)),
  );

  Widget _unitField(_Row r, {bool dense = false}) =>
      _unitInput(r, dense: dense, onChanged: () => setState(() {}));

  /// Next on the keyboard moves through every amount field, row by row.
  void _next(FocusNode from) {
    final order = [for (final r in rows) ...r.amountFocus];
    final i = order.indexOf(from);
    if (i >= 0 && i + 1 < order.length) {
      order[i + 1].requestFocus();
    } else {
      from.unfocus();
    }
  }

  TextInputAction _actionAfter(FocusNode f) =>
      rows.isNotEmpty && rows.last.amountFocus.last == f
      ? TextInputAction.done
      : TextInputAction.next;

  Widget _quantityField(_Row r, {bool dense = true}) => _quantityInput(
    r,
    hidden: state.hidden,
    dense: dense,
    action: TextInputAction.next,
    onChanged: () => setState(() {}),
    onSubmitted: () => _next(r.quantityFocus),
  );

  Widget _priceField(_Row r, {bool dense = true}) => _priceInput(
    r,
    hidden: state.hidden,
    dense: dense,
    action: _actionAfter(r.priceFocus),
    // A typed price is the user's own, so the note about the fetched one
    // goes.
    onChanged: () => setState(() {
      r.liveNote = null;
      r.liveFailed = false;
    }),
    onSubmitted: () => _next(r.priceFocus),
  );

  /// Home currency first, then the others in this entry.
  List<String> get _heldCurrencies => [
    state.home,
    for (final r in rows)
      if (r.currency != state.home) r.currency,
  ];

  String _typeLabel(_Row r) {
    final name = r.name.text.trim();
    return name.isEmpty ? 'Type' : 'Type of $name';
  }

  /// The item's change since the previous entry. For an asset that had a
  /// value, its percentage too, on a second line. A debt gets none: paying
  /// a loan down is good news, but a smaller share of a loan reads as a
  /// loss.
  Widget _itemChange(_Row r) {
    final p = _previousOf(r);
    final v = r.amount;
    if (p == null || v == null) return const Text('–');
    final diff = (r.owed ? -v : v) - p.signedValue;
    final state = this.state;
    final c = context.colors;
    if (state.hidden) {
      return AmountText(mask, style: TextStyle(color: c.muted));
    }
    final color = diff == 0
        ? c.muted
        : diff > 0
        ? c.gain
        : c.loss;
    final amount = Text(
      formatMoney(diff, r.currency, signed: true, indian: state.indian),
      style: TextStyle(color: color),
    );
    final percent = r.owed || p.owed || diff == 0
        ? null
        : growthPercent(diff, p.value);
    if (percent == null) return amount;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        amount,
        Text(
          formatPercent(percent),
          style: TextStyle(color: color, fontSize: 12),
        ),
      ],
    );
  }

  String _inHome(_Row r) {
    final v = r.amount;
    if (v == null) return '–';
    final h = rates.convert(r.owed ? -v : v, r.currency, state.home);
    if (h == null) return 'No rate';
    return Fmt(state).total(h);
  }

  /// Phones: each item is a row with its value field, so a month's values
  /// can be typed one after another with the keyboard's Next key. Tapping
  /// the item's name opens the sheet for its name, currency and type.
  Widget _phoneList() {
    final c = context.colors;
    if (rows.isEmpty) {
      return Text('No items yet.', style: TextStyle(color: c.muted));
    }
    return Card(
      child: Column(
        children: [
          for (final r in rows) ...[
            _phoneRow(r),
            if (r != rows.last) const Divider(),
          ],
        ],
      ),
    );
  }

  Widget _phoneRow(_Row r) {
    final c = context.colors;
    final fmt = Fmt(state);
    final name = r.name.text.trim().isEmpty ? 'Unnamed item' : r.name.text;
    final prev = _previousOf(r);
    final details = Semantics(
      button: true,
      // Read as "double tap to edit name, currency and type".
      onTapHint: 'edit name, currency and type',
      child: InkWell(
        onTap: () => _addOrEditOnPhone(r),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(
                '${r.currency} · ${r.typeLabel}',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              if (r.byQuantity)
                AmountText(switch (r.amount) {
                  final v? => 'now ${fmt.money(v, r.currency)}',
                  null =>
                    'Type the ${_quantityLabel(r).toLowerCase()} and price',
                }, style: TextStyle(color: c.muted, fontSize: 13)),
              if (prev != null)
                AmountText(
                  'was ${fmt.money(prev.value, prev.currency)}',
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
              // The change goes under "was", on a line of its own.
              if (_changeOf(r) case final change?)
                Text(
                  change.text,
                  style: TextStyle(color: change.color, fontSize: 13),
                ),
            ],
          ),
        ),
      ),
    );
    final field = Semantics(
      label: 'Value of ${r.spokenName}',
      child: TextField(
        controller: r.value,
        focusNode: r.valueFocus,
        obscureText: state.hidden,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: _actionAfter(r.valueFocus),
        inputFormatters: [_amountChars],
        decoration: InputDecoration(
          hintText: '0',
          prefixText: '${currencyOf(r.currency).symbol} ',
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _next(r.valueFocus),
      ),
    );
    final remove = IconButton(
      tooltip: 'Remove ${r.spokenName}',
      icon: const Icon(Icons.close, size: 18),
      onPressed: () => _remove(r),
    );
    // A weight or count and its price go under the name, side by side,
    // or one under the other when the text is large.
    if (r.byQuantity) {
      final big = textFactor(context) > 1.3;
      final quantity = _quantityField(r, dense: false);
      final price = _priceField(r, dense: false);
      return Padding(
        key: r.key,
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: details),
                remove,
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 4),
              child: big
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [quantity, price],
                    )
                  : Row(
                      children: [
                        Expanded(flex: 2, child: quantity),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text('×', style: TextStyle(color: c.muted)),
                        ),
                        Expanded(flex: 3, child: price),
                      ],
                    ),
            ),
            _liveLine(r),
          ],
        ),
      );
    }
    // With large text the field goes under the name, at full width.
    final stacked = textFactor(context) > 1.3;
    return Padding(
      key: r.key,
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: details),
                    remove,
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12, top: 4),
                  child: field,
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: details),
                const SizedBox(width: 12),
                SizedBox(width: 140, child: field),
                remove,
              ],
            ),
    );
  }

  /// The item's change since the previous entry, as text and its colour,
  /// such as "+₹2,50,000 (+10.0%)". Null when the value is the same, there
  /// is nothing to compare or amounts are hidden. Debts get no percentage,
  /// as on computers.
  ({String text, Color color})? _changeOf(_Row r) {
    final p = _previousOf(r);
    final v = r.amount;
    if (p == null || v == null || state.hidden) return null;
    final diff = (r.owed ? -v : v) - p.signedValue;
    if (diff == 0) return null;
    final c = context.colors;
    final color = diff > 0 ? c.gain : c.loss;
    final amount = formatMoney(
      diff,
      r.currency,
      signed: true,
      indian: state.indian,
    );
    final percent = r.owed || p.owed ? null : growthPercent(diff, p.value);
    return (
      text: percent == null ? amount : '$amount (${formatPercent(percent)})',
      color: color,
    );
  }

  /// The optional money added since the previous entry, with its currency.
  Widget _moneyAdded() {
    final c = context.colors;
    final prev = previous;
    final since = prev == null ? null : formatDate(prev.date);
    final field = Semantics(
      label: since == null ? 'Money added' : 'Money added since $since',
      child: TextField(
        controller: _added,
        focusNode: _addedFocus,
        obscureText: state.hidden,
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[0-9.,\\-$minus]')),
        ],
        decoration: InputDecoration(
          hintText: 'Optional',
          prefixText: '${currencyOf(_addedCurrency).symbol} ',
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
    final currency = Semantics(
      label: 'Currency of money added',
      child: CurrencyField(
        value: _addedCurrency,
        dense: true,
        onChanged: (v) => setState(() => _addedCurrency = v),
      ),
    );
    final grow = textFactor(context);
    // With large text or a narrow screen the currency goes under the field.
    final stacked = MediaQuery.sizeOf(context).width < 420 * grow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Money added'),
        Text(
          '${since == null ? 'New money you put in' : 'New money you put in since $since'}, '
          'such as savings from your pay. Use a minus sign for money you took out. '
          'Leave it empty if you don’t know. It splits the change in net worth into what you saved and what grew.',
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
        const SizedBox(height: 8),
        if (stacked)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [field, currency],
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 420 * grow),
              child: Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 12),
                  SizedBox(width: 110 * grow, child: currency),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// "Money added +₹5,000 · Growth +₹1,200 (+0.5%)". Growth is the rest of
  /// the change, and its percentage is of net worth before plus half the
  /// money added, as on Breakdown.
  Widget _addedSplit(double change, double added, double? before) {
    final c = context.colors;
    final home = state.home;
    return Wrap(
      spacing: 6,
      children: [
        Text('Money added', style: TextStyle(color: c.muted)),
        AmountText(Fmt(state).total(added, currency: home, signed: true)),
        Text('· Growth', style: TextStyle(color: c.muted)),
        ChangeText(
          change - added,
          currency: home,
          base: before == null ? null : before + added / 2,
        ),
      ],
    );
  }

  Widget _totalBox() {
    final c = context.colors;
    final home = state.home;
    final draft = _draft();
    final totals = entryTotals(draft, home);
    final prev = previous;
    final split = prev == null || totals == null
        ? null
        : changeBetween(prev, draft, home);
    final before = prev == null ? null : entryNet(prev, home);
    final fmt = Fmt(state);
    // Side by side when there's room; otherwise the change since the last
    // entry goes under the total.
    final stacked =
        MediaQuery.sizeOf(context).width < 560 * textFactor(context);
    final since = split == null
        ? null
        : Column(
            crossAxisAlignment: stacked
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.end,
            children: [
              Text(
                'Since ${formatDate(prev!.date)}',
                style: TextStyle(color: c.muted),
              ),
              ChangeText(
                split.total,
                currency: home,
                base: before,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          );
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Net worth in $home', style: TextStyle(color: c.muted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: AmountText(
            totals == null
                ? 'Needs rates'
                : fmt.total(totals.net, currency: home),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
        ),
        if (split != null)
          Wrap(
            spacing: 6,
            children: [
              Text('Balances', style: TextStyle(color: c.muted)),
              ChangeText(split.balances, currency: home, base: before),
              Text('· Exchange rate', style: TextStyle(color: c.muted)),
              ChangeText(split.rates, currency: home, base: before),
            ],
          ),
        if (split != null && addedIn(draft, home) != null)
          _addedSplit(split.total, addedIn(draft, home)!, before),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  main,
                  if (since != null) ...[const SizedBox(height: 8), since],
                ],
              )
            : Row(
                children: [
                  Expanded(child: main),
                  ?since,
                ],
              ),
      ),
    );
  }
}

/// The phone's "Add item" sheet.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.row,
    required this.isNew,
    required this.currencies,
  });
  final _Row row;
  final bool isNew;
  final List<String> currencies;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  /// A copy of the row, so Cancel leaves the row as it was.
  late final _Row draft = _Row(
    name: widget.row.name.text,
    value: widget.row.value.text,
    quantity: widget.row.quantity.text,
    price: widget.row.price.text,
    currency: widget.row.currency,
    type: widget.row.type,
    kind: widget.row.kind,
    mode: widget.row.mode,
    unit: widget.row.unit,
    live: widget.row.live,
  );
  String? error;

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  void _done() {
    if (draft.name.text.trim().isEmpty) {
      setState(() => error = 'Give the item a name.');
      return;
    }
    if (draft.byQuantity) {
      final q = draft.quantityAmount;
      final p = draft.priceAmount;
      if (q == null || q < 0) {
        setState(
          () => error = draft.mode == AmountMode.weight
              ? 'Enter a weight of zero or more.'
              : 'Enter a number of ${unitNoun(draft.type)} of zero or more.',
        );
        return;
      }
      if (p == null || p < 0) {
        setState(() => error = 'Enter a price of zero or more.');
        return;
      }
      if (draft.amount == null) {
        setState(() => error = 'The quantity or price is too large.');
        return;
      }
    } else {
      final v = parseAmount(draft.value.text);
      if (v == null || v < 0) {
        setState(() => error = 'Enter a value of zero or more.');
        return;
      }
    }
    widget.row
      ..name.text = draft.name.text.trim()
      ..value.text = draft.value.text.trim()
      ..quantity.text = draft.quantity.text.trim()
      ..price.text = draft.price.text.trim()
      ..currency = draft.currency
      ..type = draft.type
      ..kind = draft.kind
      ..mode = draft.mode
      ..unit = draft.unit
      ..live = draft.live;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hidden = AppScope.of(context).hidden;
    final type = draft.type;
    final kind = draft.kind;
    void changed() => setState(() {});
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.isNew ? 'Add item' : 'Edit item',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: draft.name,
              autofocus: widget.isNew,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            CurrencyField(
              label: 'Currency',
              value: draft.currency,
              onChanged: (v) => setState(() => draft.currency = v),
            ),
            const SizedBox(height: 12),
            TypeField(
              label: 'Type',
              type: type,
              kind: kind,
              currencies: [draft.currency, ...widget.currencies],
              onChanged: (t, k) => setState(() => draft.setType(t, k)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(
                [
                  if (kind != null) 'Counts as ${type.label}.',
                  type.owed
                      ? 'Something you owe, subtracted from your total.'
                      : 'Something you own, added to your total.',
                ].join(' '),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
            if (draft.modes.length > 1) ...[
              const SizedBox(height: 8),
              _modeInput(
                draft,
                onChanged: (m) => setState(() => draft.setMode(m)),
              ),
            ],
            const SizedBox(height: 12),
            if (draft.byQuantity) ...[
              if (draft.mode == AmountMode.weight) ...[
                _unitInput(draft, onChanged: changed),
                const SizedBox(height: 12),
              ],
              _quantityInput(draft, hidden: hidden, onChanged: changed),
              const SizedBox(height: 12),
              _priceInput(draft, hidden: hidden, onChanged: changed),
              if (AppScope.of(context).livePricesAvailable &&
                  liveKinds(
                    draft.type,
                    draft.kind,
                    draft.mode,
                    draft.currency,
                  ).isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      if (await _pickLivePrice(
                            context,
                            AppScope.read(context),
                            draft,
                          ) &&
                          mounted) {
                        setState(() {});
                      }
                    },
                    icon: const Icon(Icons.sell_outlined, size: 16),
                    label: Text(
                      draft.liveLink?.label ?? 'Use a live price',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (draft.amount case final v?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: AmountText(
                    'Worth ${Fmt(AppScope.of(context)).money(v, draft.currency)}',
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ),
            ] else
              TextField(
                controller: draft.value,
                obscureText: hidden,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [_amountChars],
                decoration: const InputDecoration(labelText: 'Value'),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _done,
              child: Text(widget.isNew ? 'Add' : 'Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows and lets the user type the rates of an entry, as the price of one
/// unit of each currency in the home currency.
class _RatesDialog extends StatefulWidget {
  const _RatesDialog({
    required this.rates,
    required this.home,
    required this.currencies,
    required this.onChanged,
    required this.onFetch,
  });

  final Rates rates;
  final String home;
  final Set<String> currencies;
  final ValueChanged<Rates> onChanged;
  final Future<Rates> Function() onFetch;

  @override
  State<_RatesDialog> createState() => _RatesDialogState();
}

class _RatesDialogState extends State<_RatesDialog> {
  late Rates rates = widget.rates;
  final controllers = <String, TextEditingController>{};
  bool fetching = false;

  List<String> get codes =>
      (widget.currencies.where((c) => c != widget.home).toList()..sort());

  @override
  void initState() {
    super.initState();
    _fill();
  }

  void _fill() {
    for (final code in codes) {
      final p = rates.price(code, widget.home);
      (controllers[code] ??= TextEditingController()).text = p == null
          ? ''
          : formatPlain(double.parse(p.toStringAsPrecision(6)));
    }
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    var r = rates;
    // Typed rates are kept with the home currency as their base.
    if (r.base != widget.home) {
      final homeUnit = r.unit(widget.home);
      r = Rates(
        base: widget.home,
        values: {
          if (homeUnit != null)
            for (final e in r.values.entries) e.key: e.value / homeUnit,
        }..remove(widget.home),
        publishedOn: r.publishedOn,
        manual: r.manual,
      );
    }
    for (final code in codes) {
      final v = parseAmount(controllers[code]!.text);
      final old = r.price(code, widget.home);
      if (v != null && v > 0 && (old == null || (old - v).abs() > old * 1e-6)) {
        r = r.withValue(code, v);
      }
    }
    widget.onChanged(r);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AlertDialog(
      title: Text(
        'Rates for ${codes.length} ${codes.length == 1 ? 'currency' : 'currencies'}',
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'The value of one unit in ${widget.home}. Rates come from '
                'the European Central Bank, through Frankfurter.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              for (final code in codes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: controllers[code],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: '1 $code in ${widget.home}',
                      prefixText: '${currencyOf(widget.home).symbol} ',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: fetching
              ? null
              : () async {
                  setState(() => fetching = true);
                  final r = await widget.onFetch();
                  if (!mounted) return;
                  setState(() {
                    rates = r;
                    fetching = false;
                    _fill();
                  });
                },
          child: Text(fetching ? 'Fetching…' : 'Fetch again'),
        ),
        FilledButton(onPressed: _apply, child: const Text('Done')),
      ],
    );
  }
}

/// Asks where [r]'s price comes from and sets it. True when the user chose,
/// even the same link again.
Future<bool> _pickLivePrice(
  BuildContext context,
  AppState state,
  _Row r,
) async {
  final choice = await showLivePriceDialog(
    context,
    itemName: r.name.text,
    type: r.type,
    kind: r.kind,
    mode: r.mode,
    currency: r.currency,
    current: r.liveLink,
    hasStockKey: state.alphaVantageKey != null,
  );
  if (choice == null) return false;
  r.live = choice.link;
  r.liveNote = null;
  r.liveFailed = false;
  return true;
}
