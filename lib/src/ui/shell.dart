// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import 'breakdown_page.dart';
import 'log_page.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Side navigation on wide screens, bottom tabs on phones.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  static const _pages = [LogPage(), BreakdownPage(), SettingsPage()];

  static const _dests = [
    (icon: Icons.show_chart, label: 'Log'),
    (icon: Icons.pie_chart_outline, label: 'Breakdown'),
    (icon: Icons.settings_outlined, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final page = IndexedStack(index: index, children: _pages);
    if (!isWide(context)) {
      return Scaffold(
        body: page,
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => index = i),
          destinations: [
            for (final d in _dests)
              NavigationDestination(icon: Icon(d.icon), label: d.label),
          ],
        ),
      );
    }
    return Scaffold(
      body: Row(
        children: [
          SizedBox(
            width: 220,
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                      child: Text(
                        'Worthly',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    for (var i = 0; i < _dests.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        child: ListTile(
                          selected: i == index,
                          selectedTileColor: c.soft,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          leading: Icon(_dests[i].icon),
                          title: Text(_dests[i].label),
                          onTap: () => setState(() => index = i),
                        ),
                      ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Your data stays on this device',
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          VerticalDivider(width: 1, color: c.line),
          Expanded(child: page),
        ],
      ),
    );
  }
}
