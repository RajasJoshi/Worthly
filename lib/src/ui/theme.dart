// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../model.dart';

/// Colours from the design.
abstract final class Palette {
  static const ink = Color(0xFF17201C);
  static const muted = Color(0xFF56635D);
  static const accent = Color(0xFF1F6F54);
  static const accentSoft = Color(0xFFE3EEE8);
  static const chart = Color(0xFF0B7A53);
  static const loss = Color(0xFFA33A24);
  static const warning = Color(0xFF8A5300);
  static const line = Color(0xFFDDE2DE);
  static const background = Color(0xFFF6F7F5);

  static const darkInk = Color(0xFFE6ECE8);
  static const darkMuted = Color(0xFFA2B0A9);
  static const darkAccent = Color(0xFF6FC7A3);
  static const darkLoss = Color(0xFFF09A85);
  static const darkLine = Color(0xFF2C3632);
  static const darkBackground = Color(0xFF111614);
  static const darkSurface = Color(0xFF19201D);
}

/// The colours one accent sets. Gains, losses and warnings keep their own
/// colours whatever the accent, so green always means up and red down.
class AccentTones {
  const AccentTones({
    required this.light,
    required this.chart,
    required this.soft,
    required this.dark,
    required this.darkSoft,
  });

  /// Buttons, links and switches in light mode.
  final Color light;

  /// The chart line and bars in light mode.
  final Color chart;

  /// Behind selected rows and badges in light mode.
  final Color soft;

  /// Buttons, the chart and switches in dark mode.
  final Color dark;
  final Color darkSoft;

  /// The tones for [accent]. [Accent.wallpaper] gives green's, which the
  /// app uses where the system has no wallpaper colour.
  static AccentTones of(Accent accent) => switch (accent) {
    Accent.green || Accent.wallpaper => const AccentTones(
      light: Palette.accent,
      chart: Palette.chart,
      soft: Palette.accentSoft,
      dark: Palette.darkAccent,
      darkSoft: Color(0xFF1E3229),
    ),
    Accent.teal => const AccentTones(
      light: Color(0xFF00676C),
      chart: Color(0xFF007279),
      soft: Color(0xFFDCEEEE),
      dark: Color(0xFF5CC9CE),
      darkSoft: Color(0xFF15302F),
    ),
    Accent.blue => const AccentTones(
      light: Color(0xFF2457A3),
      chart: Color(0xFF1F5FBF),
      soft: Color(0xFFE2EAF6),
      dark: Color(0xFF8AB4F8),
      darkSoft: Color(0xFF1B2A40),
    ),
    Accent.indigo => const AccentTones(
      light: Color(0xFF474DA6),
      chart: Color(0xFF4A50BE),
      soft: Color(0xFFE8E8F7),
      dark: Color(0xFFAAADF5),
      darkSoft: Color(0xFF26284A),
    ),
    Accent.purple => const AccentTones(
      light: Color(0xFF773C9B),
      chart: Color(0xFF8040AA),
      soft: Color(0xFFF1E6F6),
      dark: Color(0xFFD3A7EE),
      darkSoft: Color(0xFF35243F),
    ),
    Accent.slate => const AccentTones(
      light: Color(0xFF44546A),
      chart: Color(0xFF4A5C75),
      soft: Color(0xFFE6E9EE),
      dark: Color(0xFFAEBBCC),
      darkSoft: Color(0xFF262D36),
    ),
  };
}

/// Colours that differ between light and dark.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.muted,
    required this.gain,
    required this.loss,
    required this.warning,
    required this.line,
    required this.chart,
    required this.soft,
  });

  final Color muted, gain, loss, warning, line, chart, soft;

  /// Green's colours in light mode.
  static const light = AppColors(
    muted: Palette.muted,
    gain: Palette.accent,
    loss: Palette.loss,
    warning: Palette.warning,
    line: Palette.line,
    chart: Palette.chart,
    soft: Palette.accentSoft,
  );

  /// Green's colours in dark mode.
  static const dark = AppColors(
    muted: Palette.darkMuted,
    gain: Palette.darkAccent,
    loss: Palette.darkLoss,
    warning: Color(0xFFE5B567),
    line: Palette.darkLine,
    chart: Palette.darkAccent,
    soft: Color(0xFF1E3229),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}

extension AppColorsOf on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

/// The app's look for one brightness. [accent] picks the colours;
/// [Accent.wallpaper] builds them from [wallpaperSeed] the way Android 12
/// and later do, and falls back to green without one. [trueBlack] makes
/// the dark backgrounds pure black, for OLED screens.
ThemeData buildTheme(
  Brightness brightness, {
  Accent accent = Accent.green,
  bool trueBlack = false,
  int? wallpaperSeed,
}) {
  final dark = brightness == Brightness.dark;
  final seed = accent == Accent.wallpaper ? wallpaperSeed : null;
  ColorScheme scheme;
  Color background;
  AppColors colors;
  if (seed != null) {
    final s = ColorScheme.fromSeed(
      seedColor: Color(seed),
      brightness: brightness,
    );
    background = dark ? s.surface : s.surfaceContainerLow;
    scheme = s.copyWith(
      surface: dark ? s.surfaceContainerLow : s.surfaceContainerLowest,
      error: dark ? Palette.darkLoss : Palette.loss,
    );
    final fixed = dark ? AppColors.dark : AppColors.light;
    colors = AppColors(
      muted: s.onSurfaceVariant,
      gain: fixed.gain,
      loss: fixed.loss,
      warning: fixed.warning,
      line: s.outlineVariant,
      chart: s.primary,
      soft: s.secondaryContainer,
    );
  } else {
    final t = AccentTones.of(accent);
    final line = dark ? Palette.darkLine : Palette.line;
    background = dark ? Palette.darkBackground : Palette.background;
    scheme = ColorScheme.fromSeed(seedColor: t.light, brightness: brightness)
        .copyWith(
          primary: dark ? t.dark : t.light,
          onPrimary: dark ? Palette.darkBackground : Colors.white,
          surface: dark ? Palette.darkSurface : Colors.white,
          onSurface: dark ? Palette.darkInk : Palette.ink,
          error: dark ? Palette.darkLoss : Palette.loss,
          outlineVariant: line,
        );
    final fixed = dark ? AppColors.dark : AppColors.light;
    colors = AppColors(
      muted: fixed.muted,
      gain: fixed.gain,
      loss: fixed.loss,
      warning: fixed.warning,
      line: line,
      chart: dark ? t.dark : t.chart,
      soft: dark ? t.darkSoft : t.soft,
    );
  }
  if (dark && trueBlack) {
    background = Colors.black;
    // Cards keep their outline, so they can be black too. Menus, dialogs
    // and the navigation bar sit a little above black so they stand out.
    scheme = scheme.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0A0A0A),
      surfaceContainer: const Color(0xFF111111),
      surfaceContainerHigh: const Color(0xFF181818),
      surfaceContainerHighest: const Color(0xFF202020),
    );
  }
  final line = colors.line;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    dividerColor: line,
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    extensions: [colors],
  );
}
