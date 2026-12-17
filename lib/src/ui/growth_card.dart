// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../growth.dart';
import '../model.dart';
import '../money.dart';
import 'chart.dart';
import 'theme.dart';
import 'widgets.dart';

/// How each type grew over 6 months, a year or all entries: a chart of the
/// type picked, and for each type its change split into what the balances
/// did and what exchange rates did.
class GrowthByTypeSection extends StatefulWidget {
  const GrowthByTypeSection({super.key});

  @override
  State<GrowthByTypeSection> createState() => _GrowthByTypeSectionState();
}

class _GrowthByTypeSectionState extends State<GrowthByTypeSection> {
  ChartRange _range = ChartRange.oneYear;

  /// The type the user tapped. The largest type is charted until then, or
  /// when the type picked isn't in the range.
  AssetClass? _picked;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final g = growthByType(
      state.entries,
      state.view,
      from: rangeStart(_range, state.today),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Growth by type',
          trailing: RangePicker(
            value: _range,
            onChanged: (r) => setState(() => _range = r),
          ),
        ),
        Card(
          // Each part is read on its own, not as one long label.
          semanticContainer: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: g == null
                ? Text(
                    'Growth by type shows once two entries in this range have rates.',
                    style: TextStyle(color: c.muted),
                  )
                : _GrowthBody(
                    growth: g,
                    picked: _picked,
                    onPick: (t) => setState(() => _picked = t),
                  ),
          ),
        ),
      ],
    );
  }
}

class _GrowthBody extends StatelessWidget {
  const _GrowthBody({
    required this.growth,
    required this.picked,
    required this.onPick,
  });

  final GrowthByType growth;
  final AssetClass? picked;
  final ValueChanged<AssetClass> onPick;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final g = growth;
    final shown =
        (picked == null ? null : g.of(picked!)) ??
        (g.owned.isNotEmpty ? g.owned.first : g.owed.first);
    final muted = TextStyle(color: c.muted, fontSize: 13);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'From ${formatDate(g.from)} to ${formatDate(g.to)}, in ${state.view}.',
          style: TextStyle(color: c.muted),
        ),
        const SizedBox(height: 12),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  const Text(
                    'Net worth',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  ChangeText(
                    g.net.total,
                    base: g.startNet,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              SplitLine(balances: g.net.balances, rates: g.net.rates),
            ],
          ),
        ),
        const Divider(height: 28),
        Semantics(
          header: true,
          child: Text(
            '${shown.type.label} over time',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 8),
        NetWorthChart(
          points: shown.series,
          format: fmt.total,
          label: shown.type.label,
          height: isWide(context) ? 220 : 180,
        ),
        const SizedBox(height: 4),
        Text('Tap a type to chart it.', style: muted),
        const Divider(height: 28),
        TypeGrowthList(growth: g, selected: shown.type, onPick: onPick),
      ],
    );
  }
}

/// Each type's growth: what you own, then what you owe. With [onPick],
/// each row is a button that picks its type, and the [selected] one is
/// highlighted.
class TypeGrowthList extends StatelessWidget {
  const TypeGrowthList({
    super.key,
    required this.growth,
    this.selected,
    this.onPick,
  });

  final GrowthByType growth;
  final AssetClass? selected;
  final ValueChanged<AssetClass>? onPick;

  @override
  Widget build(BuildContext context) {
    final g = growth;
    final muted = TextStyle(color: context.colors.muted, fontSize: 13);
    final pick = onPick;

    Widget group(String title, List<TypeGrowth> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: muted.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        for (final r in rows)
          _GrowthRow(
            row: r,
            selected: r.type == selected,
            onTap: pick == null ? null : () => pick(r.type),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (g.owned.isNotEmpty) group('You own', g.owned),
        if (g.owned.isNotEmpty && g.owed.isNotEmpty) const Divider(height: 24),
        if (g.owed.isNotEmpty) ...[
          group('You owe', g.owed),
          const SizedBox(height: 4),
          Text(
            'For a debt, the change is what it did to your net worth, so paying it down shows as a rise.',
            style: muted,
          ),
        ],
      ],
    );
  }
}

/// One type: its total at the end, what it did to net worth over the
/// range and, when exchange rates moved it, how much of that came from
/// each. A button that charts the type when [onTap] is given.
class _GrowthRow extends StatelessWidget {
  const _GrowthRow({
    required this.row,
    required this.selected,
    required this.onTap,
  });

  final TypeGrowth row;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fmt = Fmt(AppScope.of(context));
    final c = context.colors;
    // Nothing here has a fixed width, so text can wrap and grow with the
    // user's text size.
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  row.type.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 12),
              AmountText(fmt.total(row.end), textAlign: TextAlign.right),
            ],
          ),
          const SizedBox(height: 2),
          ChangeText(row.change, base: row.owed ? null : row.start),
          SplitLine(balances: row.balances, rates: row.rates),
        ],
      ),
    );
    final tap = onTap;
    if (tap == null) return MergeSemantics(child: content);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        onTapHint: 'chart it',
        child: Material(
          color: selected ? c.soft : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: tap,
            child: content,
          ),
        ),
      ),
    );
  }
}

/// "+$100 from balances · +$20 from exchange rates". Left out when
/// exchange rates moved nothing, as the whole change is then the balances.
class SplitLine extends StatelessWidget {
  const SplitLine({super.key, required this.balances, required this.rates});
  final double balances;
  final double rates;

  @override
  Widget build(BuildContext context) {
    if (rates.round() == 0) return const SizedBox.shrink();
    final muted = TextStyle(color: context.colors.muted, fontSize: 12);
    const small = TextStyle(fontSize: 12);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 12,
        runSpacing: 2,
        children: [
          Wrap(
            spacing: 4,
            children: [
              ChangeText(balances, style: small),
              Text('from balances', style: muted),
            ],
          ),
          Wrap(
            spacing: 4,
            children: [
              ChangeText(rates, style: small),
              Text('from exchange rates', style: muted),
            ],
          ),
        ],
      ),
    );
  }
}
