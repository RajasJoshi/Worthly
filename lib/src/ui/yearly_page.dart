// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../money.dart';
import '../yearly.dart';
import 'chart.dart';
import 'growth_card.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens the report for [year].
Future<void> openYearReport(BuildContext context, int year) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => YearReportPage(year: year)));

/// "2025", or "2026 so far" for the year that isn't over.
String yearTitle(int year, DateTime today) =>
    year == today.year ? '$year so far' : '$year';

/// Every year with entries, newest first: where net worth ended and how it
/// changed. Tapping a year opens its report.
class YearsSection extends StatelessWidget {
  const YearsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final reports = yearlyReports(state.entries, state.view);
    if (reports.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Year by year'),
        Card(
          child: Column(
            children: [
              for (final r in reports) ...[
                _YearRow(report: r),
                if (r != reports.last) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _YearRow extends StatelessWidget {
  const _YearRow({required this.report});
  final YearReport report;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final r = report;
    final title = yearTitle(r.year, state.today);
    // Nothing has a fixed width, so the row wraps and grows with the
    // user's text size.
    return MergeSemantics(
      child: Semantics(
        button: true,
        onTapHint: 'open the report',
        child: InkWell(
          onTap: () => openYearReport(context, r.year),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          AmountText(fmt.total(r.end)),
                        ],
                      ),
                      const SizedBox(height: 2),
                      if (r.growth == null)
                        Text(
                          'One entry so far',
                          style: TextStyle(color: c.muted, fontSize: 13),
                        )
                      else
                        ChangeText(
                          r.change.total,
                          base: r.start,
                          style: const TextStyle(fontSize: 13),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                ExcludeSemantics(
                  child: Icon(Icons.chevron_right, color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One year's report: where net worth started and ended, how it changed,
/// a chart of the year and how each type grew.
class YearReportPage extends StatelessWidget {
  const YearReportPage({super.key, required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final title = yearTitle(year, state.today);
    YearReport? report;
    for (final r in yearlyReports(state.entries, state.view)) {
      if (r.year == year) report = r;
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: const [ViewCurrencyButton(), HideButton()],
      ),
      body: report == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No entry in $year has rates in ${state.view}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted),
                ),
              ),
            )
          : _ReportBody(report: report),
    );
  }
}

class _ReportBody extends StatelessWidget {
  const _ReportBody({required this.report});
  final YearReport report;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final r = report;
    final current = r.year == state.today.year;
    final growth = r.growth;

    final from = r.startsInYear
        ? 'From your first entry, on ${formatDate(r.from)},'
        : 'From your last entry before ${r.year}, on ${formatDate(r.from)},';
    final to = current
        ? 'to your latest entry, on ${formatDate(r.to)}'
        : 'to your last entry of ${r.year}, on ${formatDate(r.to)}';
    final count = r.entries == 1 ? '1 entry' : '${r.entries} entries';

    final split = r.change.rates.round() == 0
        ? null
        : '${fmt.total(r.change.balances, signed: true)} from balances · '
              '${fmt.total(r.change.rates, signed: true)} from exchange rates';

    final cards = <Widget>[
      StatCard(
        label: r.startsInYear ? 'First entry' : 'Start of year',
        value: AmountText(fmt.total(r.start)),
        note: formatDate(r.from),
      ),
      StatCard(
        label: current ? 'Latest entry' : 'End of year',
        value: AmountText(fmt.total(r.end)),
        note: formatDate(r.to),
      ),
      StatCard(
        label: 'Change',
        value: growth == null
            ? const Text('–')
            : ChangeText(r.change.total, base: r.start),
        note: growth == null ? 'Needs a second entry' : split,
      ),
    ];

    final points = [
      for (final p in chartSeries(state.entries, state.view, from: r.from))
        if (!p.date.isAfter(r.to)) p,
    ];

    return PageBody(
      children: [
        Text(
          '$from $to, in ${state.view}. $count in ${r.year}.',
          style: TextStyle(color: c.muted),
        ),
        const SizedBox(height: 12),
        _Cards(cards: cards),
        if (growth != null) ...[
          SectionTitle('Net worth in ${r.year}'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: NetWorthChart(
                points: points,
                format: fmt.total,
                label: 'Net worth in ${r.year}',
                height: isWide(context) ? 240 : 180,
              ),
            ),
          ),
          const SectionTitle('Growth by type'),
          Card(
            // Each type is read on its own, not as one long label.
            semanticContainer: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TypeGrowthList(growth: growth),
            ),
          ),
        ] else ...[
          const SizedBox(height: 16),
          Text(
            'The change and growth by type show once ${r.year} has a second entry.',
            style: TextStyle(color: c.muted),
          ),
        ],
      ],
    );
  }
}

/// Three cards in a row when there's room for them at the user's text
/// size. Otherwise the start and end side by side with the change under
/// them, or, with large text on a phone, one under the other.
class _Cards extends StatelessWidget {
  const _Cards({required this.cards});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final grow = textFactor(context);
      Widget row(List<Widget> cards) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final card in cards) ...[
              Expanded(child: card),
              if (card != cards.last) const SizedBox(width: 12),
            ],
          ],
        ),
      );
      if (box.maxWidth >= 720 * grow) return row(cards);
      final lines = box.maxWidth >= 340 * grow
          ? [row(cards.sublist(0, 2)), cards[2]]
          : cards;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines) ...[
            line,
            if (line != lines.last) const SizedBox(height: 8),
          ],
        ],
      );
    },
  );
}
