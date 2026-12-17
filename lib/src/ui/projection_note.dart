// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../money.dart';
import '../projection.dart';
import 'theme.dart';
import 'widgets.dart';

/// Says where net worth is heading under the chart, and what that comes
/// from: how many entries, over how long. With too short a history it
/// says what a projection needs instead. Nothing shows before the second
/// entry, when the chart itself says it is waiting.
class ProjectionNote extends StatelessWidget {
  const ProjectionNote({
    super.key,
    required this.series,
    required this.projection,
  });

  /// The entries the chart shows, oldest first.
  final List<({DateTime date, double net})> series;
  final Projection? projection;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final muted = TextStyle(color: c.muted, fontSize: 12);
    final p = projection;
    String pace(double v) => !state.hidden && v.round() == 0
        ? 'about level'
        : '${fmt.total(roughly(v), signed: true)} a month';
    if (p == null) {
      if (series.length < 2) return const SizedBox.shrink();
      final n = series.length;
      final span = daysBetween(series.first.date, series.last.date);
      return Text(
        'A projection shows once the chart has $projectionMinEntries '
        'entries over ${describeDays(projectionMinDays)}. It has '
        '$n ${n == 1 ? 'entry' : 'entries'} '
        '${span == 0 ? 'on one day' : 'over ${describeDays(span)}'}.',
        style: muted,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AmountText(
          'If the trend holds: about ${fmt.total(roughly(p.value))} by '
          '${formatDate(p.to)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        AmountText(
          'Trend: ${pace(p.perMonth)}, a straight line fitted to '
          '${p.entries} entries over ${describeDays(p.days)} (dashed on the '
          'chart). A guide, not a promise.',
          style: muted,
        ),
      ],
    );
  }
}
