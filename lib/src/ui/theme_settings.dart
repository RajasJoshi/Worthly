// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../model.dart';
import 'theme.dart';
import 'widgets.dart';

/// The accent colour and true black choices on the Settings screen.
class ThemeChoices extends StatelessWidget {
  const ThemeChoices({super.key});

  static String label(Accent a) => switch (a) {
    Accent.green => 'Green',
    Accent.teal => 'Teal',
    Accent.blue => 'Blue',
    Accent.indigo => 'Indigo',
    Accent.purple => 'Purple',
    Accent.slate => 'Slate',
    Accent.wallpaper => 'Wallpaper',
  };

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.settings;
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final seed = state.wallpaperSeed;
    // Wallpaper colours come only from Android 12 and later, and lead the
    // row there. A file copied from a phone keeps the choice, and shows
    // green, on other devices.
    final accents = [
      if (seed != null || s.accent == Accent.wallpaper) Accent.wallpaper,
      for (final a in Accent.values)
        if (a != Accent.wallpaper) a,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Colour', style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in accents)
                    _Swatch(
                      label: label(a),
                      colour: _swatchColour(a, dark, seed),
                      wallpaper: a == Accent.wallpaper,
                      selected: s.accent == a,
                      onTap: () => state.updateSettings(s.copyWith(accent: a)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(switch (s.accent) {
                Accent.wallpaper when seed == null =>
                  'This device has no wallpaper colours, so Worthly shows '
                      'green. They need Android 12 or later.',
                Accent.wallpaper => 'From your wallpaper',
                final a => label(a),
              }, style: TextStyle(color: c.muted)),
            ],
          ),
        ),
        const Divider(),
        SwitchListTile(
          title: const Text('True black'),
          subtitle: Text(
            s.appearance == Appearance.light
                ? 'Only in dark mode.'
                : 'Pure black backgrounds in dark mode, which save power on '
                      'OLED screens.',
            style: TextStyle(color: c.muted),
          ),
          value: s.trueBlack,
          onChanged: s.appearance == Appearance.light
              ? null
              : (v) => state.updateSettings(s.copyWith(trueBlack: v)),
        ),
      ],
    );
  }

  static Color _swatchColour(Accent a, bool dark, int? seed) {
    if (a == Accent.wallpaper && seed != null) {
      return ColorScheme.fromSeed(
        seedColor: Color(seed),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).primary;
    }
    final t = AccentTones.of(a);
    return dark ? t.dark : t.light;
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.label,
    required this.colour,
    required this.wallpaper,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color colour;
  final bool wallpaper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final onColour =
        ThemeData.estimateBrightnessForColor(colour) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.onSurface
                    : c.line,
                width: selected ? 2 : 1,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
              child: Icon(
                selected
                    ? Icons.check
                    : (wallpaper ? Icons.wallpaper_outlined : null),
                size: 20,
                color: onColour,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
