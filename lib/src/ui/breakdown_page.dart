// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../currencies.dart';
import '../money.dart';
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
                                  child: Text(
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
                    child: Text(text, style: TextStyle(color: c.muted)),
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
              subtitle: Text(
                '${fmt.money(r.item.value, r.item.currency)} · ${r.item.currency}',
                style: TextStyle(color: c.muted),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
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
