// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../calc.dart';
import '../currencies.dart';
import '../model.dart';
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

/// What the app lock needs on this platform, in the words the platform's
/// own settings use.
String screenLockName(TargetPlatform platform) => switch (platform) {
  TargetPlatform.windows => 'Windows Hello',
  TargetPlatform.iOS => 'a passcode',
  TargetPlatform.macOS => 'a login password',
  _ => 'a screen lock',
};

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

  /// How much of [item] is held, such as "20 g", or null for an item
  /// entered by value.
  String? quantity(Item item) => switch (item.holding) {
    null => null,
    _ when state.hidden => mask,
    final h => formatQuantity(
      h.quantity,
      h.unit,
      item.type,
      indian: state.indian && item.currency == 'INR',
    ),
  };
}

/// [text] as screen readers should say it: "hidden" for each hidden
/// amount, instead of six dots. Null when nothing in it is hidden.
String? spokenAmounts(String text) =>
    text.contains(mask) ? text.replaceAll(mask, 'hidden') : null;

/// Text that may hold amounts. While amounts are hidden, screen readers say
/// "hidden" for each one.
class AmountText extends StatelessWidget {
  const AmountText(this.text, {super.key, this.style, this.textAlign});
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    textAlign: textAlign,
    semanticsLabel: spokenAmounts(text),
  );
}

/// Reads [message] out on screen readers that take announcements. Android
/// reads changes to a live region instead, so the text that shows the
/// message should be one too.
void announce(BuildContext context, String message) {
  if (Theme.of(context).platform == TargetPlatform.android) return;
  if (!MediaQuery.supportsAnnounceOf(context)) return;
  unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    ),
  );
}

/// A signed change, green for up and red for down.
///
/// With [base], the net worth the change started from, the change is also
/// shown as a percentage of it, such as +₹2,39,451 (+8.5%). The percentage
/// is left out when [base] is zero or below (see [growthPercent]), when the
/// change rounds to nothing and while amounts are hidden.
class ChangeText extends StatelessWidget {
  const ChangeText(
    this.value, {
    super.key,
    this.style,
    this.currency,
    this.base,
  });
  final double value;
  final TextStyle? style;
  final String? currency;
  final double? base;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final color = state.hidden || value.round() == 0
        ? c.muted
        : value > 0
        ? c.gain
        : c.loss;
    final amount = Fmt(state).total(value, currency: currency, signed: true);
    final b = base;
    final percent = state.hidden || b == null || value.round() == 0
        ? null
        : growthPercent(value, b);
    return AmountText(
      percent == null ? amount : '$amount (${formatPercent(percent)})',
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

/// Picks an item's type: a broad type (assets, then debts), or an account
/// type from one country, which sets the broad type it counts as.
class TypeField extends StatelessWidget {
  const TypeField({
    super.key,
    required this.type,
    required this.kind,
    required this.onChanged,
    this.currencies = const [],
    this.label,
    this.semanticLabel,
    this.dense = false,
  });

  final AssetClass type;
  final AccountKind? kind;
  final void Function(AssetClass type, AccountKind? kind) onChanged;

  /// Currencies the user holds, home first. Their countries' account types
  /// are listed first.
  final List<String> currencies;
  final String? label;

  /// Read by screen readers, such as "Type of HDFC PPF".
  final String? semanticLabel;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    DropdownMenuItem<Object> heading(String text) => DropdownMenuItem(
      enabled: false,
      child: Text(
        text,
        style: TextStyle(
          color: c.muted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    DropdownMenuItem<Object> option(Object value, String title, String hint) =>
        DropdownMenuItem(
          value: value,
          child: dense
              ? Text(title, overflow: TextOverflow.ellipsis)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, overflow: TextOverflow.ellipsis),
                    Text(
                      hint,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                  ],
                ),
        );
    final items = [
      heading('You own'),
      for (final t in AssetClass.assets) option(t, t.label, t.hint),
      heading('You owe'),
      for (final t in AssetClass.debts) option(t, t.label, t.hint),
      for (final r in Region.ordered(currencies)) ...[
        heading(r.name),
        for (final k in AccountKind.inRegion(r))
          option(k, k.label, '${k.hint}. Counts as ${k.type.label}.'),
      ],
    ];
    return Semantics(
      label: semanticLabel,
      child: DropdownButtonFormField<Object>(
        initialValue: kind ?? type,
        isExpanded: true,
        itemHeight: dense ? null : 56,
        decoration: InputDecoration(labelText: label),
        items: items,
        // The closed field shows the name alone, on one line.
        selectedItemBuilder: (_) => [
          for (final i in items)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(switch (i.value) {
                final AccountKind k => k.label,
                final AssetClass t => t.label,
                _ => '',
              }, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => switch (v) {
          final AccountKind k => onChanged(k.type, k),
          final AssetClass t => onChanged(t, null),
          _ => null,
        },
      ),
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
              AmountText(note!, style: TextStyle(color: c.muted, fontSize: 12)),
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
          AmountText(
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
    final compact =
        textFactor(context) > 1.3 &&
        MediaQuery.sizeOf(context).width < 600 * textFactor(context);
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
              // With large text on a narrow screen only the code shows,
              // so the page title keeps its room.
              Text(
                compact ? state.view : 'Show in ${state.view}',
                semanticsLabel: 'Show in ${state.view}',
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

/// A list row with a name on the left and an amount on the right. Not a
/// ListTile, whose right side has a fixed height that two lines of large
/// text don't fit in. With large text on a narrow screen the amount goes
/// under the name, so neither is squeezed.
class AmountRow extends StatelessWidget {
  const AmountRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amount,
    this.note,
  });
  final Widget title;
  final Widget subtitle;
  final Widget amount;
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final grow = textFactor(context);
    final stacked = grow > 1.3 && MediaQuery.sizeOf(context).width < 600 * grow;
    final left = DefaultTextStyle.merge(
      style: const TextStyle(fontSize: 16),
      child: title,
    );
    if (stacked) {
      return MergeSemantics(
        child: _padded(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [left, subtitle, amount, ?note],
          ),
        ),
      );
    }
    return MergeSemantics(
      child: _padded(
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [left, subtitle],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [amount, ?note],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _padded(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: child,
  );
}

/// 6 months, 1 year or all entries. Buttons side by side, or a menu when
/// large text on a narrow screen leaves them too little room.
class RangePicker extends StatelessWidget {
  const RangePicker({super.key, required this.value, required this.onChanged});
  final ChartRange value;
  final ValueChanged<ChartRange> onChanged;

  static String label(ChartRange r) => switch (r) {
    ChartRange.sixMonths => '6 months',
    ChartRange.oneYear => '1 year',
    ChartRange.all => 'All',
  };

  @override
  Widget build(BuildContext context) {
    final grow = textFactor(context);
    if (grow > 1.3 && MediaQuery.sizeOf(context).width < 600 * grow) {
      return Semantics(
        label: 'Chart range',
        child: DropdownButton<ChartRange>(
          value: value,
          items: [
            for (final r in ChartRange.values)
              DropdownMenuItem(value: r, child: Text(label(r))),
          ],
          onChanged: (r) => r == null ? null : onChanged(r),
        ),
      );
    }
    return SegmentedButton<ChartRange>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        for (final r in ChartRange.values)
          ButtonSegment(value: r, label: Text(label(r))),
      ],
      selected: {value},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

/// How much larger than normal the user's text size makes body text: 1 at
/// the default size, 2 at 200%.
double textFactor(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) / 14;

void showSnack(BuildContext context, String text, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action));
}
