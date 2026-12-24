// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../model.dart';
import 'shell.dart';
import 'theme.dart';
import 'update_ui.dart';
import 'welcome_page.dart';
import 'widgets.dart';

class WorthlyApp extends StatelessWidget {
  const WorthlyApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          title: 'Worthly',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(
            Brightness.light,
            accent: state.settings.accent,
            wallpaperSeed: state.wallpaperSeed,
          ),
          darkTheme: buildTheme(
            Brightness.dark,
            accent: state.settings.accent,
            trueBlack: state.settings.trueBlack,
            wallpaperSeed: state.wallpaperSeed,
          ),
          themeMode: switch (state.settings.appearance) {
            Appearance.system => ThemeMode.system,
            Appearance.light => ThemeMode.light,
            Appearance.dark => ThemeMode.dark,
          },
          builder: (context, child) => AppScope(state: state, child: child!),
          home: const _Root(),
        ),
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _wentAway = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Lock again only after the app was really in the background, not when
    // the unlock prompt itself briefly took focus.
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _wentAway = true;
    } else if (s == AppLifecycleState.resumed && _wentAway) {
      _wentAway = false;
      AppScope.read(context).resumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (state.locked) return const LockScreen();
    if (state.settings.homeCurrency == null) return const WelcomePage();
    final updates = state.updates;
    if (updates == null) return const Shell();
    return UpdateGate(updates: updates, child: const Shell());
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool trying = false;

  late final AppLifecycleListener _lifecycle;

  Future<void> _unlock() async {
    if (trying) return;
    setState(() => trying = true);
    await AppScope.read(context).unlock();
    if (mounted) setState(() => trying = false);
  }

  @override
  void initState() {
    super.initState();
    // Tries again when the app comes back from the device settings, so
    // setting up a screen lock there is all it takes. Only after a try
    // that found no screen lock: that try showed no prompt, so this can't
    // loop.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (AppScope.read(context).needsScreenLock) unawaited(_unlock());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final noScreenLock = AppScope.of(context).needsScreenLock;
    final lockName = screenLockName(Theme.of(context).platform);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: c.chart),
              const SizedBox(height: 16),
              Text(
                'Worthly is locked',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                noScreenLock
                    ? 'This device has no screen lock right now, so Worthly '
                          "can't check that it's you. Your data is still "
                          'here. Set up $lockName in your device settings, '
                          'then come back.'
                    : 'Your amounts are hidden until you unlock.',
                style: TextStyle(color: c.muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: trying ? null : _unlock,
                icon: Icon(noScreenLock ? Icons.refresh : Icons.fingerprint),
                label: Text(noScreenLock ? 'Try again' : 'Unlock'),
              ),
              if (!noScreenLock) ...[
                const SizedBox(height: 8),
                Text(
                  'Use your fingerprint, face or device PIN.',
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
