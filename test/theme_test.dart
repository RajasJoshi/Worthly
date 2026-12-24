// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';
import 'package:worthly/src/ui/app.dart';
import 'package:worthly/src/ui/theme.dart';
import 'package:worthly/src/wallpaper_colours.dart';

import 'helpers.dart';

class FakeWallpaper implements WallpaperColours {
  FakeWallpaper(this.colour);
  int? colour;
  int reads = 0;

  @override
  Future<int?> seed() async {
    reads++;
    return colour;
  }
}

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

/// Wallpapers of very different colours, to try Material You's colours.
const wallpapers = <int>[
  0xFFD32F2F, // red
  0xFFFFEB3B, // yellow
  0xFF1E88E5, // blue
  0xFF43A047, // green
  0xFF9E9E9E, // grey
  0xFFE91E63, // pink
  0xFF6D4C41, // brown
  0xFF000000,
  0xFFFFFFFF,
];

/// Every theme the app can show.
Iterable<(String, ThemeData)> allThemes() sync* {
  for (final b in Brightness.values) {
    for (final black in [false, true]) {
      if (b == Brightness.light && black) continue;
      final name = '${b.name}${black ? ' true black' : ''}';
      for (final a in Accent.values) {
        if (a == Accent.wallpaper) continue;
        yield ('${a.name} $name', buildTheme(b, accent: a, trueBlack: black));
      }
      for (final w in wallpapers) {
        yield (
          'wallpaper ${w.toRadixString(16)} $name',
          buildTheme(
            b,
            accent: Accent.wallpaper,
            trueBlack: black,
            wallpaperSeed: w,
          ),
        );
      }
    }
  }
}

AppData _data(Settings s) => AppData(
  settings: s,
  entries: [
    entry(DateTime(2026, 11, 20), const [
      Item(name: 'Cash', currency: 'USD', value: 2500),
    ], id: 'a'),
  ],
);

Future<AppState> _pump(
  WidgetTester tester, {
  Settings settings = const Settings(homeCurrency: 'USD'),
  WallpaperColours? wallpaper,
}) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = AppState(
    storage: MemoryStorage(_data(settings)),
    rates: RateSource(client: fakeRates()),
    device: FakeDevice(),
    clock: () => DateTime(2026, 12, 14, 10),
    wallpaper: wallpaper,
  );
  await state.init();
  await tester.pumpWidget(WorthlyApp(state: state));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings').last);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('True black'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _tapSwatch(WidgetTester tester, String label) async {
  final f = find.bySemanticsLabel(label);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

ThemeData _shown(WidgetTester tester) =>
    Theme.of(tester.element(find.text('Colour')));

void main() {
  group('settings file', () {
    test('keeps the accent and true black', () {
      const s = Settings(accent: Accent.purple, trueBlack: true);
      final back = Settings.fromJson(s.toJson());
      expect(back.accent, Accent.purple);
      expect(back.trueBlack, isTrue);
    });

    test('older files and unknown accents read as green, not black', () {
      final old = Settings.fromJson({'appearance': 'dark'});
      expect(old.accent, Accent.green);
      expect(old.trueBlack, isFalse);
      expect(Settings.fromJson({'accent': 'neon'}).accent, Accent.green);
    });
  });

  group('colours', () {
    test('green is the look the app always had', () {
      final light = buildTheme(Brightness.light);
      expect(light.colorScheme.primary, Palette.accent);
      expect(light.extension<AppColors>()!.chart, Palette.chart);
      final dark = buildTheme(Brightness.dark);
      expect(dark.colorScheme.primary, Palette.darkAccent);
      expect(dark.scaffoldBackgroundColor, Palette.darkBackground);
    });

    test('wallpaper without a system colour shows green', () {
      final t = buildTheme(Brightness.light, accent: Accent.wallpaper);
      expect(t.colorScheme.primary, Palette.accent);
    });

    test('gains and losses keep their colours whatever the accent', () {
      for (final (name, t) in allThemes()) {
        final c = t.extension<AppColors>()!;
        final dark = t.brightness == Brightness.dark;
        expect(
          c.gain,
          dark ? Palette.darkAccent : Palette.accent,
          reason: name,
        );
        expect(c.loss, dark ? Palette.darkLoss : Palette.loss, reason: name);
      }
    });

    test('true black makes backgrounds and cards black, in dark mode only', () {
      for (final a in Accent.values) {
        final t = buildTheme(
          Brightness.dark,
          accent: a,
          trueBlack: true,
          wallpaperSeed: 0xFF1E88E5,
        );
        expect(t.scaffoldBackgroundColor, Colors.black, reason: a.name);
        expect(t.colorScheme.surface, Colors.black, reason: a.name);
        expect(t.appBarTheme.backgroundColor, Colors.black, reason: a.name);
      }
      final light = buildTheme(Brightness.light, trueBlack: true);
      expect(light.scaffoldBackgroundColor, Palette.background);
    });

    test('text and controls are readable in every theme', () {
      for (final (name, t) in allThemes()) {
        final s = t.colorScheme;
        final c = t.extension<AppColors>()!;
        final backs = {
          'background': t.scaffoldBackgroundColor,
          'card': s.surface,
        };
        for (final MapEntry(key: where, value: back) in backs.entries) {
          // Text: WCAG AA, 4.5 to 1.
          for (final MapEntry(key: what, value: fore) in {
            'text': s.onSurface,
            'muted text': c.muted,
            'buttons': s.primary,
            'chart': c.chart,
            'gains': c.gain,
            'losses': c.loss,
            'warnings': c.warning,
            'errors': s.error,
          }.entries) {
            expect(
              contrast(fore, back),
              greaterThanOrEqualTo(4.5),
              reason: '$name: $what on $where',
            );
          }
        }
        expect(
          contrast(s.onPrimary, s.primary),
          greaterThanOrEqualTo(4.5),
          reason: '$name: button labels',
        );
        expect(
          contrast(s.onSurface, c.soft),
          greaterThanOrEqualTo(4.5),
          reason: '$name: text on highlights',
        );
        // Icons on highlights: 3 to 1 for shapes.
        for (final MapEntry(key: what, value: fore) in {
          'chart': c.chart,
          'losses': c.loss,
        }.entries) {
          expect(
            contrast(fore, c.soft),
            greaterThanOrEqualTo(3),
            reason: '$name: $what on highlights',
          );
        }
        // Cards are told apart from the background by their outline.
        expect(
          contrast(c.line, t.scaffoldBackgroundColor),
          greaterThanOrEqualTo(1.2),
          reason: '$name: card outlines',
        );
      }
    });
  });

  group('wallpaper colours', () {
    test('are read when the app opens and again when it comes back', () async {
      final w = FakeWallpaper(0xFF1E88E5);
      final state = AppState(
        storage: MemoryStorage(_data(const Settings(homeCurrency: 'USD'))),
        rates: RateSource(client: fakeRates()),
        device: FakeDevice(),
        wallpaper: w,
      );
      await state.init();
      expect(state.wallpaperSeed, 0xFF1E88E5);
      var told = 0;
      state.addListener(() => told++);
      w.colour = 0xFFD32F2F;
      state.resumed();
      await pumpEventQueue();
      expect(state.wallpaperSeed, 0xFFD32F2F);
      expect(told, greaterThan(0));
      expect(w.reads, 2);
    });

    test('nothing is asked on platforms without them', () async {
      final none = SystemWallpaperColours(android: false);
      expect(await none.seed(), isNull);
    });
  });

  group('settings screen', () {
    testWidgets('picking a colour changes the app and is saved', (
      tester,
    ) async {
      final state = await _pump(tester);
      expect(find.bySemanticsLabel('Wallpaper'), findsNothing);
      expect(_shown(tester).colorScheme.primary, Palette.accent);
      await _tapSwatch(tester, 'Blue');
      expect(state.settings.accent, Accent.blue);
      expect(
        _shown(tester).colorScheme.primary,
        AccentTones.of(Accent.blue).light,
      );
      final saved = await (state.storage as MemoryStorage).load();
      expect(saved!.settings.accent, Accent.blue);
    });

    testWidgets('wallpaper colours are offered when the device has them', (
      tester,
    ) async {
      final state = await _pump(tester, wallpaper: FakeWallpaper(0xFFD32F2F));
      await _tapSwatch(tester, 'Wallpaper');
      expect(state.settings.accent, Accent.wallpaper);
      final want = ColorScheme.fromSeed(seedColor: const Color(0xFFD32F2F))
          .primary;
      expect(_shown(tester).colorScheme.primary, want);
    });

    testWidgets('a wallpaper choice from another device says it shows green', (
      tester,
    ) async {
      await _pump(
        tester,
        settings: const Settings(homeCurrency: 'USD', accent: Accent.wallpaper),
      );
      expect(find.textContaining('no wallpaper colours'), findsOneWidget);
      expect(_shown(tester).colorScheme.primary, Palette.accent);
    });

    testWidgets('true black turns on in dark mode', (tester) async {
      final state = await _pump(
        tester,
        settings: const Settings(
          homeCurrency: 'USD',
          appearance: Appearance.dark,
        ),
      );
      await tester.tap(find.text('True black'));
      await tester.pumpAndSettle();
      expect(state.settings.trueBlack, isTrue);
      expect(_shown(tester).scaffoldBackgroundColor, Colors.black);
    });

    testWidgets('true black is off while the app is always light', (
      tester,
    ) async {
      final state = await _pump(
        tester,
        settings: const Settings(
          homeCurrency: 'USD',
          appearance: Appearance.light,
        ),
      );
      expect(find.text('Only in dark mode.'), findsOneWidget);
      await tester.tap(find.text('True black'));
      await tester.pumpAndSettle();
      expect(state.settings.trueBlack, isFalse);
    });
  });
}
