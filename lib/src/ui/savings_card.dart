// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../money.dart';
import '../savings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Saving and growth over 6 months, a year or all entries: the money added
/// per month on average, and how much of the change in net worth was
/// money added and how much was growth.
///
/// Shows only once some entry has money added, so nothing changes for
/// people who don't record it.
class SavingsSection extends StatefulWidget {
  const SavingsSection({super.key});

  @override
  State<SavingsSection> createState() => _SavingsSectionState();
}

class _SavingsSectionState extends State<SavingsSection> {
  ChartRange _range = ChartRange.oneYear;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!anyMoneyAdded(state.entries)) return const SizedBox.shrink();
    final c = context.colors;
    final s = savingsSummary(
      state.entries,
      state.view,
      from: rangeStart(_range, state.today),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Saving and growth',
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
            child: s == null
                ? Text(
                    'No change from one entry to the next in this range has money added yet.',
                    style: TextStyle(color: c.muted),
                  )
                : _SavingsBody(summary: s),
          ),
        ),
      ],
    );
  }
}

class _SavingsBody extends StatelessWidget {
  const _SavingsBody({required this.summary});
  final SavingsSummary summary;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final s = summary;
    final muted = TextStyle(color: c.muted, fontSize: 13);
    final perMonth = s.perMonth;
    final percent = state.hidden ? null : s.percent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'From ${formatDate(s.from)} to ${formatDate(s.to)}, in ${state.view}.',
          style: TextStyle(color: c.muted),
        ),
        if (s.partial)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Covers ${s.periods.length} of ${s.changes} changes from one entry to the next. The others have no money added.',
              style: muted,
            ),
          ),
        const SizedBox(height: 12),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Saving per month', style: TextStyle(color: c.muted)),
              if (perMonth == null)
                Text(
                  'Shows once the changes cover four weeks or more.',
                  style: muted,
                )
              else ...[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AmountText(
                    fmt.total(perMonth),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text('on average, from the money you added', style: muted),
              ],
            ],
          ),
        ),
        const Divider(height: 28),
        _Line(
          label: 'Money you added',
          value: AmountText(fmt.total(s.added, signed: true)),
        ),
        _Line(label: 'Growth', value: ChangeText(s.growth)),
        _Line(
          label: 'Change in net worth',
          value: ChangeText(
            s.change,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        if (percent != null)
          _Line(
            label: 'Growth, not counting money added',
            value: Text(formatPercent(percent)),
          ),
        const SizedBox(height: 12),
        Text(
          'Saving per month is the money you added, on average. Worthly '
          'doesn’t know your income, so it can’t show saving as a share of '
          'it. Growth is the rest of the change: markets, interest, fees and '
          'exchange rates.',
          style: muted,
        ),
      ],
    );
  }
}

/// A label and its value, side by side, or the value under the label with
/// large text.
class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final text = Text(label);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: textFactor(context) > 1.3
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [text, value],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: text),
                  const SizedBox(width: 12),
                  value,
                ],
              ),
      ),
    );
  }
}
