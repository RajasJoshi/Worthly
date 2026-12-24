// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../model.dart';
import '../money.dart';
import '../projection.dart';
import '../savings.dart';
import 'backup_ui.dart';
import 'chart.dart';
import 'entry_page.dart';
import 'flows.dart';
import 'goal_ui.dart';
import 'projection_note.dart';
import 'theme.dart';
import 'update_ui.dart';
import 'widgets.dart';

Future<void> openEntry(BuildContext context, {Entry? entry}) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => EntryPage(existing: entry)));

class LogPage extends StatefulWidget {
  const LogPage({super.key});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  ChartRange _range = ChartRange.oneYear;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final wide = isWide(context);
    if (state.entries.isEmpty) return const _EmptyLog();

    final view = state.view;
    final fmt = Fmt(state);
    final latest = state.latest!;
    final totals = entryTotals(latest, view);
    final prev = previousEntry(state.entries, latest, view);
    final split = prev == null ? null : changeBetween(prev, latest, view);
    final before = prev == null ? null : entryNet(prev, view);
    final missing = state.entriesMissingRates;
    final series = chartSeries(
      state.entries,
      view,
      from: rangeStart(_range, state.today),
    );
    final projection = projectNetWorth(series);

    final cards = <Widget>[
      StatCard(
        label: 'Net worth',
        value: AmountText(
          totals == null ? 'No rates yet' : fmt.total(totals.net),
        ),
        note: totals == null
            ? null
            : 'Owned ${fmt.total(totals.owned)} · owed ${fmt.total(totals.owed)}',
      ),
      StatCard(
        label: 'Since last entry',
        value: split == null
            ? const Text('–')
            : ChangeText(split.total, base: before),
        note: prev == null ? null : 'Since ${formatDate(prev.date)}',
      ),
      StatCard(
        label: 'From your balances',
        value: split == null
            ? const Text('–')
            : ChangeText(split.balances, base: before),
        note: 'Money in, out, market moves',
      ),
      StatCard(
        label: 'From exchange rates',
        value: split == null
            ? const Text('–')
            : ChangeText(split.rates, base: before),
        note: 'Same balances, new rates',
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Log'),
        actions: [
          const ViewCurrencyButton(),
          const HideButton(),
          if (wide)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: FilledButton.icon(
                onPressed: () => openEntry(context),
                icon: const Icon(Icons.add),
                label: const Text('New entry'),
              ),
            ),
        ],
      ),
      floatingActionButton: wide
          ? null
          : FloatingActionButton.extended(
              onPressed: () => openEntry(context),
              icon: const Icon(Icons.add),
              label: const Text('New entry'),
            ),
      body: PageBody(
        children: [
          if (state.updates != null) UpdateNotice(updates: state.updates!),
          if (state.autoBackupProblem != null) const BackupProblemNotice(),
          if (state.reminderDue)
            _Notice(
              text:
                  'It has been over ${state.settings.reminder.span} since '
                  'your last entry, on ${formatDate(latest.date)}.',
              action: 'New entry',
              onPressed: () => openEntry(context),
            ),
          if (missing.isNotEmpty)
            _Notice(
              text: missing.length == 1
                  ? 'The entry for ${formatDate(missing.first.date)} has no rates yet, so it is left off the chart.'
                  : '${missing.length} entries have no rates yet, so they are left off the chart.',
              action: 'Fetch rates',
              onPressed: () async {
                final n = await state.fillMissingRates();
                if (!context.mounted) return;
                showSnack(
                  context,
                  n == 0
                      ? 'Could not fetch rates. You can type them in each entry.'
                      : 'Added rates to $n ${n == 1 ? 'entry' : 'entries'}.',
                );
              },
            ),
          if (wide)
            _StatCards(cards: cards)
          else
            _PhoneSummary(totals: totals, split: split, before: before),
          const GoalSection(),
          SectionTitle(
            'Net worth over time',
            trailing: RangePicker(
              value: _range,
              onChanged: (r) => setState(() => _range = r),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (series.length >= 2) ...[
                    _RangeChange(series),
                    const SizedBox(height: 8),
                  ],
                  NetWorthChart(
                    points: series,
                    format: fmt.total,
                    height: wide ? 260 : 200,
                    projection: projection,
                  ),
                  if (series.length >= 2) ...[
                    const SizedBox(height: 8),
                    ProjectionNote(series: series, projection: projection),
                  ],
                ],
              ),
            ),
          ),
          if (wide) ...[
            const SectionTitle('Entries'),
            const EntryTable(),
          ] else ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const HistoryPage()),
                ),
                child: Text(
                  'See all ${state.entries.length} ${state.entries.length == 1 ? 'entry' : 'entries'}',
                ),
              ),
            ),
          ],
          const SizedBox(height: 72),
        ],
      ),
    );
  }
}

class _PhoneSummary extends StatelessWidget {
  const _PhoneSummary({
    required this.totals,
    required this.split,
    required this.before,
  });
  final Totals? totals;
  final ChangeSplit? split;

  /// Net worth at the previous entry, for the percentages.
  final double? before;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final t = totals;
    final s = split;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Net worth', style: TextStyle(color: c.muted)),
        // Shrinks rather than breaking the number over two lines.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: AmountText(
            t == null ? 'No rates yet' : fmt.total(t.net),
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
          ),
        ),
        if (t != null)
          AmountText(
            'Owned ${fmt.total(t.owned)} · owed ${fmt.total(t.owed)}',
            style: TextStyle(color: c.muted),
          ),
        if (s != null) ...[
          const SizedBox(height: 4),
          // Wraps, so a long change with its percentage fits a phone.
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              ChangeText(
                s.total,
                base: before,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text('since last entry', style: TextStyle(color: c.muted)),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Builder(
                builder: (context) {
                  final parts = [
                    for (final (label, value) in [
                      ('From your balances', s.balances),
                      ('From exchange rates', s.rates),
                    ])
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                          ChangeText(value, base: before),
                        ],
                      ),
                  ];
                  // One above the other with large text, so each change
                  // has the whole width.
                  if (textFactor(context) > 1.3) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: parts,
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final p in parts) Expanded(child: p)],
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// How net worth changed across the chart's range: from its first point to
/// its last, in amount and percentage.
class _RangeChange extends StatelessWidget {
  const _RangeChange(this.series);
  final List<({DateTime date, double net})> series;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final first = series.first;
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        ChangeText(
          series.last.net - first.net,
          base: first.net,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          'since ${formatDate(first.date)}',
          style: TextStyle(color: c.muted),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.action,
    required this.onPressed,
  });
  final String text;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // A live region, so screen readers read the notice when it appears.
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: c.soft,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                Expanded(child: Text(text)),
                TextButton(onPressed: onPressed, child: Text(action)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLog extends StatelessWidget {
  const _EmptyLog();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Text('Log')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.edit_note, size: 48, color: c.muted),
                const SizedBox(height: 12),
                Text(
                  'No entries yet',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'Add each thing you own or owe, its currency and its value today.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => openEntry(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Add first entry'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => startImport(context),
                  child: const Text('Import a spreadsheet'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _LogRow = ({Entry entry, double? net, double? change, double? base});

/// Rows of (entry, net, change since the entry before, that entry's net)
/// newest first.
List<_LogRow> _rows(List<Entry> entries, String view) {
  final out = <_LogRow>[];
  double? lastNet;
  for (final e in entries) {
    final net = entryNet(e, view);
    out.add((
      entry: e,
      net: net,
      change: net != null && lastNet != null ? net - lastNet : null,
      base: lastNet,
    ));
    if (net != null) lastNet = net;
  }
  return out.reversed.toList();
}

/// The table of entries on wide screens.
class EntryTable extends StatelessWidget {
  const EntryTable({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final rows = _rows(state.entries, state.view);
    // The column shows only once some entry has money added.
    final added = anyMoneyAdded(state.entries);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: box.maxWidth < 600 ? 600 : box.maxWidth,
            ),
            child: DataTable(
              columns: [
                const DataColumn(label: Text('Date')),
                const DataColumn(label: Text('Net worth'), numeric: true),
                const DataColumn(label: Text('Change'), numeric: true),
                if (added)
                  const DataColumn(label: Text('Money added'), numeric: true),
                const DataColumn(label: Text('')),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    cells: [
                      DataCell(Text(formatDate(r.entry.date))),
                      DataCell(
                        AmountText(
                          r.net == null ? 'No rates' : fmt.total(r.net!),
                          style: TextStyle(
                            color: r.net == null ? c.warning : null,
                          ),
                        ),
                      ),
                      DataCell(
                        r.change == null
                            ? const Text('–')
                            : ChangeText(r.change!, base: r.base),
                      ),
                      if (added)
                        DataCell(switch (addedIn(r.entry, state.view)) {
                          final v? => AmountText(fmt.total(v, signed: true)),
                          null => const Text('–'),
                        }),
                      DataCell(
                        TextButton(
                          onPressed: () => openEntry(context, entry: r.entry),
                          child: const Text('Edit'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// All entries, for phones.
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final rows = _rows(state.entries, state.view);
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: const [HideButton()],
      ),
      body: ListView.separated(
        itemCount: rows.length,
        separatorBuilder: (_, _) => const Divider(),
        itemBuilder: (context, i) {
          final r = rows[i];
          final n = r.entry.items.length;
          final added = addedIn(r.entry, state.view);
          return MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: () => openEntry(context, entry: r.entry),
                child: AmountRow(
                  title: Text(formatDate(r.entry.date)),
                  subtitle: AmountText(
                    [
                      '$n ${n == 1 ? 'item' : 'items'}',
                      if (added != null)
                        '${fmt.total(added, signed: true)} added',
                    ].join(' · '),
                    style: TextStyle(color: c.muted),
                  ),
                  amount: AmountText(
                    r.net == null ? 'No rates' : fmt.total(r.net!),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: r.net == null ? c.warning : null,
                    ),
                  ),
                  note: r.change == null
                      ? null
                      : ChangeText(
                          r.change!,
                          base: r.base,
                          style: const TextStyle(fontSize: 12),
                        ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Four cards in a row when there's room for them at the user's text size,
/// otherwise two rows of two.
class _StatCards extends StatelessWidget {
  const _StatCards({required this.cards});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      Widget row(List<Widget> cards) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final card in cards) ...[
            Expanded(child: card),
            if (card != cards.last) const SizedBox(width: 12),
          ],
        ],
      );
      if (box.maxWidth >= 960 * textFactor(context)) return row(cards);
      return Column(
        children: [
          row(cards.sublist(0, 2)),
          const SizedBox(height: 12),
          row(cards.sublist(2)),
        ],
      );
    },
  );
}
