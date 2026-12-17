// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../currencies.dart';
import '../goal.dart';
import '../model.dart';
import '../money.dart';
import 'theme.dart';
import 'widgets.dart';

/// The goal as one line, such as "₹1,00,00,000 by 31 Dec 2030".
String goalSummary(Fmt fmt, Goal goal) {
  final amount = fmt.total(goal.amount, currency: goal.currency);
  return goal.by == null ? amount : '$amount by ${formatDate(goal.by!)}';
}

/// A percentage of a goal, rounded down so 99.9% never shows as 100%.
String goalPercent(double fraction) {
  final p = fraction * 100;
  if (p >= 10 || p == 0) return '${p.floor()}%';
  return '${(p * 10).floor() / 10}%';
}

/// The goal and how close the latest entry is to it, on the Log page.
class GoalSection extends StatelessWidget {
  const GoalSection({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final goal = state.data.goal;
    if (goal == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Goal',
          trailing: TextButton.icon(
            onPressed: () => showGoalDialog(context),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit goal'),
          ),
        ),
        Card(
          // Each line is read on its own.
          semanticContainer: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: GoalProgressView(
              goal: goal,
              progress: state.goalProgressNow,
            ),
          ),
        ),
      ],
    );
  }
}

class GoalProgressView extends StatelessWidget {
  const GoalProgressView({
    super.key,
    required this.goal,
    required this.progress,
  });

  final Goal goal;
  final GoalProgress? progress;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fmt = Fmt(state);
    final c = context.colors;
    final muted = TextStyle(color: c.muted);
    final p = progress;

    final lines = <Widget>[
      AmountText(
        goalSummary(fmt, goal),
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w600),
      ),
    ];

    if (p == null) {
      lines.add(
        Text(
          'Progress shows once an entry has a rate for '
          'the ${currencyNameInSentence(goal.currency)}.',
          style: muted,
        ),
      );
    } else if (state.hidden) {
      // The share of the goal would let someone work the amounts out.
      lines.add(Text('Progress is hidden with the amounts.', style: muted));
    } else {
      final percent = goalPercent(p.fraction);
      lines.add(
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: p.fraction,
            minHeight: 10,
            color: c.gain,
            backgroundColor: c.soft,
            semanticsLabel: 'Progress towards your goal',
            semanticsValue: percent,
          ),
        ),
      );
      lines.add(
        p.reached
            ? Text(
                'You reached your goal. Well done!',
                style: TextStyle(color: c.gain, fontWeight: FontWeight.w600),
              )
            : AmountText(
                '$percent of the way there, with '
                '${fmt.total(p.toGo, currency: goal.currency)} to go.',
              ),
      );
      final perMonth = p.perMonth;
      if (perMonth != null) {
        lines.add(
          AmountText(
            'That is about '
            '${fmt.total(perMonth, currency: goal.currency)} a month '
            'until ${formatDate(goal.by!)}.',
          ),
        );
      } else if (p.missedDate) {
        lines.add(
          Text(
            'The date you set, ${formatDate(goal.by!)}, has passed. '
            'You can set a new one with Edit goal.',
            style: TextStyle(color: c.warning),
          ),
        );
      }
    }
    if (p != null) {
      lines.add(
        Text('From your entry on ${formatDate(p.asOf)}.', style: muted),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: lines,
    );
  }
}

/// Sets, changes or removes the goal.
Future<void> showGoalDialog(BuildContext context) async {
  final state = AppScope.read(context);
  final result = await showDialog<_GoalResult>(
    context: context,
    builder: (_) => AppScope(
      state: state,
      child: _GoalDialog(existing: state.data.goal, home: state.home),
    ),
  );
  if (result == null || !context.mounted) return;
  await state.setGoal(result.goal);
  if (!context.mounted) return;
  showSnack(context, result.goal == null ? 'Goal removed.' : 'Goal saved.');
}

class _GoalResult {
  const _GoalResult(this.goal);
  final Goal? goal;
}

class _GoalDialog extends StatefulWidget {
  const _GoalDialog({required this.existing, required this.home});
  final Goal? existing;
  final String home;

  @override
  State<_GoalDialog> createState() => _GoalDialogState();
}

class _GoalDialogState extends State<_GoalDialog> {
  late final amount = TextEditingController(
    text: widget.existing == null ? '' : formatPlain(widget.existing!.amount),
  );
  late String currency = widget.existing?.currency ?? widget.home;
  late DateTime? by = widget.existing?.by;
  String? error;

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  void _save() {
    final v = parseAmount(amount.text);
    if (v == null || v <= 0) {
      setState(() => error = 'Type an amount above zero.');
      announce(context, 'Type an amount above zero.');
      return;
    }
    Navigator.pop(
      context,
      _GoalResult(Goal(amount: v, currency: currency, by: by)),
    );
  }

  Future<void> _pickDate() async {
    final today = AppScope.read(context).today;
    final picked = await showDatePicker(
      context: context,
      initialDate: by != null && !by!.isBefore(today)
          ? by!
          : DateTime(today.year + 1, today.month, today.day),
      firstDate: today,
      lastDate: DateTime(today.year + 100),
      helpText: 'Reach the goal by',
    );
    if (picked != null) setState(() => by = dateOnly(picked));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    return AlertDialog(
      title: Text(widget.existing == null ? 'Set a goal' : 'Edit goal'),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              'The net worth you are aiming for. Worthly shows how close '
              'your latest entry is.',
              style: TextStyle(color: c.muted),
            ),
            TextField(
              controller: amount,
              autofocus: widget.existing == null,
              obscureText: state.hidden,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: 'Goal amount',
                prefixText: '${currencyOf(currency).symbol} ',
                errorText: error,
              ),
              onSubmitted: (_) => _save(),
            ),
            CurrencyField(
              label: 'Currency',
              value: currency,
              onChanged: (v) => setState(() => currency = v),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    by == null
                        ? 'Add a date (optional)'
                        : 'By ${formatDate(by!)}',
                  ),
                ),
                if (by != null)
                  TextButton(
                    onPressed: () => setState(() => by = null),
                    child: const Text('No date'),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (widget.existing != null)
          TextButton(
            onPressed: () => Navigator.pop(context, const _GoalResult(null)),
            style: TextButton.styleFrom(foregroundColor: c.loss),
            child: const Text('Remove goal'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save goal')),
      ],
    );
  }
}
