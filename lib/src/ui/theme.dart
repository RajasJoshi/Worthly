// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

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

  static const light = AppColors(
    muted: Palette.muted,
    gain: Palette.accent,
    loss: Palette.loss,
    warning: Palette.warning,
    line: Palette.line,
    chart: Palette.chart,
    soft: Palette.accentSoft,
  );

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

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Palette.accent,
        brightness: brightness,
      ).copyWith(
        primary: dark ? Palette.darkAccent : Palette.accent,
        onPrimary: dark ? Palette.darkBackground : Colors.white,
        surface: dark ? Palette.darkSurface : Colors.white,
        onSurface: dark ? Palette.darkInk : Palette.ink,
        error: dark ? Palette.darkLoss : Palette.loss,
        outlineVariant: dark ? Palette.darkLine : Palette.line,
      );
  final line = dark ? Palette.darkLine : Palette.line;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? Palette.darkBackground : Palette.background,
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
      backgroundColor: dark ? Palette.darkBackground : Palette.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    extensions: [dark ? AppColors.dark : AppColors.light],
  );
}
