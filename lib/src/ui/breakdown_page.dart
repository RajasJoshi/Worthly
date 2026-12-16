// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../currencies.dart';
import '../money.dart';
import 'growth_card.dart';
import 'theme.dart';
import 'widgets.dart';

class BreakdownPage extends StatelessWidget {
  const BreakdownPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final latest = state.latest;
    final b = latest == null ? null : breakdownOf(latest, state.view);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Breakdown'),
        actions: const [ViewCurrencyButton(), HideButton()],
      ),
      body: b == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  latest == null
                      ? 'Add an entry to see what your net worth is made of.'
                      : 'Your latest entry has no rates yet. Add them to see the breakdown.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted),
                ),
              ),
            )
          : PageBody(
              children: [
                Text(
                  'From your entry on ${formatDate(latest!.date)}, in ${state.view}.',
                  style: TextStyle(color: c.muted),
                ),
                const SectionTitle('By type'),
                _TypeCard(breakdown: b),
                const GrowthByTypeSection(),
                const SectionTitle('Net in each currency'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        for (final s in b.byCurrency)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 56,
                                  child: Text(
                                    s.currency,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: s.share,
                                      minHeight: 10,
                                      color: s.net < 0 ? c.loss : c.chart,
                                      backgroundColor: c.soft,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 56,
                                  child: Text(
                                    '${(s.share * 100).round()}%',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(color: c.muted),
                                  ),
                                ),
                                SizedBox(
                                  width: 140,
                                  child: AmountText(
                                    fmt.total(s.net),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_sensitivity(b, state.view, fmt) case final text?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AmountText(text, style: TextStyle(color: c.muted)),
                  ),
                SectionTitle('You own ${fmt.total(b.totals.owned)}'),
                _ItemTable(rows: b.owned),
                if (b.owed.isNotEmpty) ...[
                  SectionTitle('You owe ${fmt.total(b.totals.owed)}'),
                  _ItemTable(rows: b.owed),
                ],
              ],
            ),
    );
  }

  /// "A 1% move in the euro changes your net worth by $X, and in the rupee
  /// by $Y." Names up to the two largest foreign currencies.
  static String? _sensitivity(Breakdown b, String view, Fmt fmt) {
    final foreign =
        b.byCurrency.where((s) => s.currency != view && s.net != 0).toList()
          ..sort((a, b) => b.net.abs().compareTo(a.net.abs()));
    if (foreign.isEmpty) return null;
    String name(String code) {
      final n = currencyOf(code).name;
      return 'the ${n[0].toLowerCase()}${n.substring(1)}';
    }

    final first = foreign.first;
    var text =
        'A 1% move in ${name(first.currency)} changes your net worth by '
        '${fmt.total(b.onePercent(first.currency).abs())}';
    if (foreign.length > 1) {
      final second = foreign[1];
      text +=
          ', and in ${name(second.currency)} by '
          '${fmt.total(b.onePercent(second.currency).abs())}';
    }
    return '$text.';
  }
}

class _ItemTable extends StatelessWidget {
  const _ItemTable({required this.rows});
  final List<ItemShare> rows;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    return Card(
      child: Column(
        children: [
          for (final r in rows) ...[
            ListTile(
              title: Text(r.item.name),
              subtitle: AmountText(
                '${r.item.typeLabel} · ${fmt.money(r.item.value, r.item.currency)} · ${r.item.currency}',
                style: TextStyle(color: c.muted),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AmountText(
                    fmt.total(r.inView),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${(r.share * 100).round()}%',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (r != rows.last) const Divider(),
          ],
        ],
      ),
    );
  }
}

/// Totals by type: what you own, then what you owe. Each share is of its
/// own group, so the percentages add up to 100 in each.
class _TypeCard extends StatelessWidget {
  const _TypeCard({required this.breakdown});
  final Breakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = breakdown;
    Widget group(String title, List<ClassShare> rows, Color color, String of) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                title,
                style: TextStyle(
                  color: c.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final r in rows) _TypeRow(row: r, color: color, of: of),
          ],
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (b.ownedByType.isNotEmpty)
              group('You own', b.ownedByType, c.chart, 'what you own'),
            if (b.ownedByType.isNotEmpty && b.owedByType.isNotEmpty)
              const Divider(height: 24),
            if (b.owedByType.isNotEmpty)
              group('You owe', b.owedByType, c.loss, 'what you owe'),
          ],
        ),
      ),
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({required this.row, required this.color, required this.of});
  final ClassShare row;
  final Color color;
  final String of;

  @override
  Widget build(BuildContext context) {
    final fmt = Fmt(AppScope.of(context));
    final c = context.colors;
    final percent = '${(row.share * 100).round()}%';
    final count = '${row.count} ${row.count == 1 ? 'item' : 'items'}';
    // Text can wrap and grow with the user's text size, so nothing here
    // has a fixed width.
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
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
                AmountText(fmt.total(row.inView), textAlign: TextAlign.right),
              ],
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: row.share,
                  minHeight: 8,
                  color: color,
                  backgroundColor: c.soft,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '$percent of $of · $count',
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
            for (final p in row.parts)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, top: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        p.kind == null
                            ? 'Other ${row.type.label.toLowerCase()}'
                            : '${p.kind!.label} · ${p.kind!.region.name}',
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 12),
                    AmountText(
                      fmt.total(p.inView),
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
