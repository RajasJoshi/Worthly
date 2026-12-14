// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../currencies.dart';
import '../money.dart';
import 'theme.dart';

/// Gives screens the app state and rebuilds them when it changes.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Formats amounts the way the settings ask, hiding them when needed.
class Fmt {
  Fmt(this.state);
  final AppState state;

  String total(double v, {String? currency, bool signed = false}) =>
      state.hidden
      ? mask
      : formatTotal(
          v,
          currency ?? state.view,
          indian: state.indian,
          signed: signed,
        );

  String money(double v, String currency) =>
      state.hidden ? mask : formatMoney(v, currency, indian: state.indian);
}

/// A signed change, green for up and red for down.
class ChangeText extends StatelessWidget {
  const ChangeText(this.value, {super.key, this.style, this.currency});
  final double value;
  final TextStyle? style;
  final String? currency;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final color = state.hidden || value.round() == 0
        ? c.muted
        : value > 0
        ? c.gain
        : c.loss;
    return Text(
      Fmt(state).total(value, currency: currency, signed: true),
      style: (style ?? const TextStyle()).copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class CurrencyField extends StatelessWidget {
  const CurrencyField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.dense = false,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String? label;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final c in currencies)
          DropdownMenuItem(
            value: c.code,
            child: Text(
              dense ? c.code : '${c.code} · ${c.name}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.note,
  });

  final String label;
  final Widget value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: c.muted, fontSize: 13)),
            const SizedBox(height: 6),
            DefaultTextStyle.merge(
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              child: value,
            ),
            if (note != null) ...[
              const SizedBox(height: 4),
              Text(note!, style: TextStyle(color: c.muted, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Text(
            text,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Centres content and keeps it to a readable width on large screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 1000});
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

class HideButton extends StatelessWidget {
  const HideButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return IconButton(
      tooltip: state.hidden ? 'Show amounts' : 'Hide amounts',
      icon: Icon(
        state.hidden
            ? Icons.visibility_outlined
            : Icons.visibility_off_outlined,
      ),
      onPressed: state.toggleHidden,
    );
  }
}

/// The "Show in" selector. It changes this view only.
class ViewCurrencyButton extends StatelessWidget {
  const ViewCurrencyButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Tooltip(
      message: 'Changes this view only. Your home currency stays in Settings.',
      child: PopupMenuButton<String>(
        initialValue: state.view,
        onSelected: state.setView,
        itemBuilder: (_) => [
          for (final c in currencies)
            PopupMenuItem(value: c.code, child: Text('${c.code} · ${c.name}')),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Show in ${state.view}'),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

void showSnack(BuildContext context, String text, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action));
}
