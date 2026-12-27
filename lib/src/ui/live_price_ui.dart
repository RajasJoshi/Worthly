// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Choosing where an item's live price comes from, and the live price
/// settings.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../model.dart';
import '../money.dart';
import 'theme.dart';
import 'widgets.dart';

/// Where Alpha Vantage gives out free keys.
const alphaVantageKeyUrl = 'https://www.alphavantage.co/support/#api-key';

/// Where AMFI lists every scheme with its code.
const amfiSchemesUrl = 'https://www.amfiindia.com/net-asset-value/nav-download';

/// The kinds of live price an item can have, by how it is entered.
enum LiveKind { none, gold, silver, coin, fund, stock }

/// The kinds of live price that fit an item of [type] entered in [mode],
/// apart from typing the price, which always fits. Account types other
/// than sovereign gold bonds are entered by value, so they get none.
List<LiveKind> liveKinds(
  AssetClass type,
  AccountKind? kind,
  AmountMode mode,
  String currency,
) {
  if (mode == AmountMode.value) return const [];
  if (mode == AmountMode.weight) return const [LiveKind.gold, LiveKind.silver];
  if (type == AssetClass.metals) return const [LiveKind.gold, LiveKind.silver];
  if (type == AssetClass.crypto) return const [LiveKind.coin];
  return [
    if (currency == 'INR') LiveKind.fund,
    LiveKind.stock,
    if (type == AssetClass.otherAsset) LiveKind.coin,
  ];
}

String liveKindLabel(LiveKind k) => switch (k) {
  LiveKind.none => 'I type the price',
  LiveKind.gold => 'Gold price',
  LiveKind.silver => 'Silver price',
  LiveKind.coin => 'Coin price',
  LiveKind.fund => 'Indian mutual fund NAV (AMFI)',
  LiveKind.stock => 'Share or ETF price (Alpha Vantage)',
};

LiveKind liveKindOf(PriceLink? link) => switch (link) {
  null => LiveKind.none,
  PriceLink(isMetal: true, symbol: 'xag') => LiveKind.silver,
  PriceLink(isMetal: true) => LiveKind.gold,
  PriceLink(feed: PriceFeed.market) => LiveKind.coin,
  PriceLink(feed: PriceFeed.amfi) => LiveKind.fund,
  PriceLink(feed: PriceFeed.alphaVantage) => LiveKind.stock,
};

/// What the dialog returns: the link to use, or none to type the price.
class LiveChoice {
  const LiveChoice(this.link);
  final PriceLink? link;
}

/// Asks where the price of an item comes from. Null when cancelled.
Future<LiveChoice?> showLivePriceDialog(
  BuildContext context, {
  required String itemName,
  required AssetClass type,
  required AccountKind? kind,
  required AmountMode mode,
  required String currency,
  required PriceLink? current,
  required bool hasStockKey,
}) => showDialog<LiveChoice>(
  context: context,
  builder: (_) => _LiveDialog(
    itemName: itemName,
    kinds: liveKinds(type, kind, mode, currency),
    byUnits: mode == AmountMode.units,
    sgb: kind?.id == 'in-sgb',
    currency: currency,
    current: current,
    hasStockKey: hasStockKey,
  ),
);

class _LiveDialog extends StatefulWidget {
  const _LiveDialog({
    required this.itemName,
    required this.kinds,
    required this.byUnits,
    required this.sgb,
    required this.currency,
    required this.current,
    required this.hasStockKey,
  });

  final String itemName;
  final List<LiveKind> kinds;
  final bool byUnits;
  final bool sgb;
  final String currency;
  final PriceLink? current;
  final bool hasStockKey;

  @override
  State<_LiveDialog> createState() => _LiveDialogState();
}

class _LiveDialogState extends State<_LiveDialog> {
  late LiveKind kind;
  late double purity;
  final symbol = TextEditingController();
  final grams = TextEditingController();
  bool pence = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final cur = widget.current;
    final k = liveKindOf(cur);
    kind = widget.kinds.contains(k)
        ? k
        : widget.kinds.isEmpty
        ? LiveKind.none
        : widget.kinds.first;
    purity = cur != null && cur.isMetal ? cur.purity : 0.999;
    if (cur != null && !cur.isMetal) {
      symbol.text = cur.feed == PriceFeed.market
          ? cur.symbol.toUpperCase()
          : cur.symbol;
      pence = cur.pence;
    }
    grams.text = switch (cur?.unitGrams) {
      final g? => formatPlain(g),
      null => widget.sgb ? '1' : '',
    };
  }

  @override
  void dispose() {
    symbol.dispose();
    grams.dispose();
    super.dispose();
  }

  String get _metal => kind == LiveKind.silver ? 'xag' : 'xau';

  List<Fineness> get _purities {
    final list = finenessesOf(_metal);
    return list.any((f) => f.value == purity)
        ? list
        : [...list, Fineness(purity, '${formatPlain(purity * 1000)} fine')];
  }

  void _use() {
    PriceLink? link;
    switch (kind) {
      case LiveKind.none:
        link = null;
      case LiveKind.gold || LiveKind.silver:
        double? g;
        if (widget.byUnits) {
          g = parseAmount(grams.text);
          if (g == null || g <= 0) {
            setState(() => error = 'Enter the grams of metal in one unit.');
            return;
          }
        }
        link = PriceLink.metal(_metal, purity: purity, unitGrams: g);
      case LiveKind.coin:
        final s = normalSymbol(PriceFeed.market, symbol.text);
        if (s == null) {
          setState(() => error = 'Enter the coin’s code, such as BTC.');
          return;
        }
        link = PriceLink.coin(s);
      case LiveKind.fund:
        final s = normalSymbol(PriceFeed.amfi, symbol.text);
        if (s == null) {
          setState(
            () => error = 'Enter the scheme code: digits only, such as 120503.',
          );
          return;
        }
        link = PriceLink.fund(s);
      case LiveKind.stock:
        final s = normalSymbol(PriceFeed.alphaVantage, symbol.text);
        if (s == null) {
          setState(
            () => error =
                'Enter the symbol, such as IBM, TSCO.LON or RELIANCE.BSE.',
          );
          return;
        }
        link = PriceLink.stock(s, pence: pence && s.endsWith('.LON'));
    }
    Navigator.pop(context, LiveChoice(link));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = TextStyle(color: c.muted, fontSize: 13);
    final name = widget.itemName.trim();
    return AlertDialog(
      title: Text(name.isEmpty ? 'Live price' : 'Live price of $name'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              DropdownButtonFormField<LiveKind>(
                key: ValueKey(('kind', kind)),
                isExpanded: true,
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'Price from'),
                items: [
                  for (final k in [LiveKind.none, ...widget.kinds])
                    DropdownMenuItem(
                      value: k,
                      child: Text(
                        liveKindLabel(k),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (k) => setState(() {
                  if (k == null) return;
                  if ((k == LiveKind.gold) != (kind == LiveKind.gold)) {
                    purity = 0.999;
                  }
                  kind = k;
                  error = null;
                }),
              ),
              ..._fields(muted),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _use, child: const Text('Use')),
      ],
    );
  }

  List<Widget> _fields(TextStyle muted) {
    switch (kind) {
      case LiveKind.none:
        return [
          Text(
            'You type the price in each entry. Nothing is fetched for this item.',
            style: muted,
          ),
        ];
      case LiveKind.gold || LiveKind.silver:
        final premium = defaultPremium(widget.currency, _metal);
        return [
          DropdownButtonFormField<double>(
            key: ValueKey(('purity', _metal, purity)),
            isExpanded: true,
            initialValue: purity,
            decoration: const InputDecoration(labelText: 'Purity'),
            items: [
              for (final f in _purities)
                DropdownMenuItem(value: f.value, child: Text(f.label)),
            ],
            onChanged: (v) => setState(() => purity = v ?? purity),
          ),
          if (widget.byUnits)
            TextField(
              controller: grams,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: 'Grams of metal in one unit',
                helperText: widget.sgb
                    ? 'Each sovereign gold bond unit is 1 gram.'
                    : 'Such as 31.1035 for a one-ounce coin.',
              ),
            ),
          Text(
            premium != 0
                ? 'The world price of pure ${_metal == 'xag' ? 'silver' : 'gold'} that day in ${widget.currency}, times the purity, plus ${formatPlain(premium)}% for India’s import duty unless you changed it in Settings > Live prices.'
                : 'The world price of pure ${_metal == 'xag' ? 'silver' : 'gold'} that day in ${widget.currency}, times the purity. Add a local premium in Settings > Live prices.',
            style: muted,
          ),
        ];
      case LiveKind.coin:
        return [
          TextField(
            controller: symbol,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Coin code',
              hintText: 'BTC',
            ),
          ),
          Text(
            'That day’s price in ${widget.currency}. Works for most large coins, such as BTC, ETH, SOL and XRP.',
            style: muted,
          ),
        ];
      case LiveKind.fund:
        return [
          TextField(
            controller: symbol,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'AMFI scheme code'),
          ),
          Text(
            'The six-digit code AMFI gives each scheme and plan, such as 120503. It is on your fund’s page and in AMFI’s NAV list. The NAV is the latest one AMFI published.',
            style: muted,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => launchUrl(
                Uri.parse(amfiSchemesUrl),
                mode: LaunchMode.externalApplication,
              ),
              child: const Text('Open AMFI’s NAV list'),
            ),
          ),
        ];
      case LiveKind.stock:
        final london = symbol.text.trim().toUpperCase().endsWith('.LON');
        return [
          TextField(
            controller: symbol,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Symbol',
              hintText: 'IBM, TSCO.LON, RELIANCE.BSE',
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (london)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: pence,
              onChanged: (v) => setState(() => pence = v ?? false),
              title: const Text('Quoted in pence'),
              subtitle: const Text(
                'Most London shares are. The price is divided by 100 to give pounds.',
              ),
            ),
          Text(
            'The latest close from Alpha Vantage, in the currency the share trades in, so set the item’s currency to match. Alpha Vantage sees which symbols you look up, but never how many you hold.'
            '${widget.hasStockKey ? '' : ' Add your free key in Settings > Live prices first.'}',
            style: muted,
          ),
        ];
    }
  }
}

/// The live price settings: whether new entries fetch prices, the
/// premiums on gold and silver, and the Alpha Vantage key.
class LivePriceSettings extends StatelessWidget {
  const LivePriceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.settings;
    final c = context.colors;
    final muted = TextStyle(color: c.muted);
    final currencies = <String>{
      state.home,
      for (final e in state.entries.reversed.take(1))
        for (final i in e.items)
          if (i.live?.isMetal ?? false) i.currency,
    }.toList();
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('Fetch live prices for new entries'),
            subtitle: Text(
              'For items you link to a price. Gold, silver and coins are fetched as one file per currency, which names only the currency and the date. Funds and shares are fetched as the notes under each item say.',
              style: muted,
            ),
            value: s.livePrices,
            onChanged: (v) => state.updateSettings(s.copyWith(livePrices: v)),
          ),
          for (final cur in currencies)
            for (final metal in metalNames.keys) ...[
              const Divider(),
              ListTile(
                title: Text('${metalNames[metal]} in $cur'),
                subtitle: Text(
                  _premiumText(s.metalPremiums, cur, metal),
                  style: muted,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editPremium(context, cur, metal),
              ),
            ],
          const Divider(),
          ListTile(
            title: const Text('Alpha Vantage key'),
            subtitle: Text(
              state.alphaVantageKey == null
                  ? 'For share and ETF prices. Free, 25 lookups a day. Not set.'
                  : 'Set. Kept on this device only, not in backups.',
              style: muted,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _editKey(context),
          ),
        ],
      ),
    );
  }

  static String _premiumText(MetalPremiums p, String cur, String metal) {
    final v = p.of(cur, metal);
    final usual = defaultPremium(cur, metal);
    final why = cur == 'INR' && usual != 0 && !p.isSet(cur, metal)
        ? ' for India’s import duty (10% customs duty and 5% cess)'
        : '';
    if (v == 0) return 'The world price, with nothing added.';
    return v > 0
        ? 'The world price plus ${formatPlain(v)}%$why.'
        : 'The world price less ${formatPlain(-v)}%.';
  }

  Future<void> _editPremium(
    BuildContext context,
    String cur,
    String metal,
  ) async {
    final state = AppScope.read(context);
    final usual = defaultPremium(cur, metal);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _FieldDialog(
        title: '${metalNames[metal]} in $cur',
        initial: formatPlain(state.settings.metalPremiums.of(cur, metal)),
        label: 'Add to the world price',
        suffix: '%',
        number: true,
        note: cur == 'INR'
            ? 'Indian prices are about the world price plus import duty, 15% since 13 May 2026. Local dealers can sell for a little less or more, so set what your jeweller or bank uses. A negative number takes some off.'
            : 'Use this when local prices differ from the world price, such as a dealer’s premium on coins. A negative number takes some off.',
        other: 'Use the usual ${formatPlain(usual)}%',
        check: (t) {
          final v = double.tryParse(t.trim().replaceAll(',', '.'));
          return v == null || v < -50 || v > 100
              ? 'Enter a percentage from −50 to 100.'
              : null;
        },
      ),
    );
    if (result == null) return;
    await state.setMetalPremium(
      cur,
      metal,
      result == _FieldDialog.otherResult
          ? null
          : double.parse(result.trim().replaceAll(',', '.')),
    );
  }

  Future<void> _editKey(BuildContext context) async {
    final state = AppScope.read(context);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _FieldDialog(
        title: 'Alpha Vantage key',
        initial: state.alphaVantageKey ?? '',
        label: 'Key',
        note: 'Share and ETF prices come from Alpha Vantage, which needs a free key. A free key allows 25 lookups a day, one for each share you link. The key stays on this device, out of the data file and its backups.',
        link: ('Get a free key', alphaVantageKeyUrl),
      ),
    );
    if (result == null || result == _FieldDialog.otherResult) return;
    await state.setAlphaVantageKey(result);
  }
}

/// A dialog with one text field. Returns the text, [otherResult] for the
/// [other] button, or null when cancelled.
class _FieldDialog extends StatefulWidget {
  const _FieldDialog({
    required this.title,
    required this.initial,
    required this.label,
    required this.note,
    this.suffix,
    this.number = false,
    this.other,
    this.link,
    this.check,
  });

  static const otherResult = '\u0000other';

  final String title;
  final String initial;
  final String label;
  final String note;
  final String? suffix;
  final bool number;
  final String? other;
  final (String, String)? link;
  final String? Function(String text)? check;

  @override
  State<_FieldDialog> createState() => _FieldDialogState();
}

class _FieldDialogState extends State<_FieldDialog> {
  late final field = TextEditingController(text: widget.initial);
  String? error;

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void _save() {
    final e = widget.check?.call(field.text);
    if (e != null) {
      setState(() => error = e);
      return;
    }
    Navigator.pop(context, field.text);
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              widget.note,
              style: TextStyle(color: context.colors.muted, fontSize: 13),
            ),
            TextField(
              controller: field,
              autofocus: true,
              keyboardType: widget.number
                  ? const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    )
                  : TextInputType.text,
              decoration: InputDecoration(
                labelText: widget.label,
                suffixText: widget.suffix,
                errorText: error,
              ),
              onSubmitted: (_) => _save(),
            ),
            if (link != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(link.$2),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: Text(link.$1),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.other case final o?)
          TextButton(
            onPressed: () => Navigator.pop(context, _FieldDialog.otherResult),
            child: Text(o),
          )
        else
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
