// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../device.dart';
import '../model.dart';
import '../money.dart';
import 'flows.dart';
import 'theme.dart';
import 'update_ui.dart';
import 'widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.settings;
    final c = context.colors;
    Future<void> set(Settings next) => state.updateSettings(next);
    final muted = TextStyle(color: c.muted);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageBody(
        maxWidth: 720,
        children: [
          if (state.loadError != null)
            Card(
              color: c.loss.withValues(alpha: 0.08),
              child: ListTile(
                leading: Icon(Icons.error_outline, color: c.loss),
                title: Text(state.loadError!),
                subtitle: const Text(
                  'Changes are not saved, so your file is left as it is. Restore a backup to carry on.',
                ),
              ),
            ),
          const SectionTitle('Money'),
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: CurrencyField(
                    label: 'Home currency',
                    value: state.home,
                    onChanged: (v) => set(s.copyWith(homeCurrency: v)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Totals are saved and shown in this.',
                      style: muted,
                    ),
                  ),
                ),
                const Divider(),
                _Choice(
                  title: 'Rupee amounts',
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: true,
                        label: Text('Indian: ₹2,50,000'),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text('International: ₹250,000'),
                      ),
                    ],
                    selected: {s.indianGrouping},
                    onSelectionChanged: (v) =>
                        set(s.copyWith(indianGrouping: v.first)),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('App'),
          Card(
            child: Column(
              children: [
                _Choice(
                  title: 'Appearance',
                  child: SegmentedButton<Appearance>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: Appearance.system,
                        label: Text('Match device'),
                      ),
                      ButtonSegment(
                        value: Appearance.light,
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: Appearance.dark,
                        label: Text('Dark'),
                      ),
                    ],
                    selected: {s.appearance},
                    onSelectionChanged: (v) =>
                        set(s.copyWith(appearance: v.first)),
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Remind me every month'),
                  subtitle: Text(
                    'Shows a reminder in the app a month after your last entry.',
                    style: muted,
                  ),
                  value: s.monthlyReminder,
                  onChanged: (v) => set(s.copyWith(monthlyReminder: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Lock the app'),
                  subtitle: Text(
                    state.lockAvailable
                        ? 'Opens only with your fingerprint, face or device '
                              'PIN. Needs '
                              '${screenLockName(Theme.of(context).platform)} '
                              'on this device.'
                        : 'Not available on this device.',
                    style: muted,
                  ),
                  value: s.lockApp && state.lockAvailable,
                  onChanged: state.lockAvailable
                      ? (v) async {
                          final lockName = screenLockName(
                            Theme.of(context).platform,
                          );
                          final result = await state.setLock(v);
                          if (!context.mounted) return;
                          switch (result) {
                            case UnlockResult.unlocked:
                              break;
                            case UnlockResult.failed:
                              showSnack(context, 'The lock was not turned on.');
                            case UnlockResult.noScreenLock:
                              showSnack(
                                context,
                                'This device has no screen lock, so the lock '
                                'was not turned on. Set up $lockName first.',
                              );
                          }
                        }
                      : null,
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Hide amounts on opening'),
                  value: s.hideOnOpen,
                  onChanged: (v) => set(s.copyWith(hideOnOpen: v)),
                ),
                if (state.updates != null) ...[
                  const Divider(),
                  SwitchListTile(
                    title: const Text('Check for updates'),
                    subtitle: Text(
                      'Asks GitHub for the latest version when Worthly opens, '
                      'and when you come back to it a day later. It sends '
                      'nothing about you or your data.',
                      style: muted,
                    ),
                    value: s.checkForUpdates,
                    onChanged: (v) => set(s.copyWith(checkForUpdates: v)),
                  ),
                ],
              ],
            ),
          ),
          const SectionTitle('Your data'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.save_alt),
                  title: const Text('Save a backup file'),
                  subtitle: Text(
                    s.lastBackupAt == null
                        ? 'No backup yet. Save one, then upload it to your cloud drive yourself.'
                        : 'Last saved ${formatDate(s.lastBackupAt!.toLocal())}'
                              '${state.data.needsBackup ? '. You have changes since then.' : '.'}',
                    style: TextStyle(
                      color: state.data.needsBackup && state.entries.isNotEmpty
                          ? c.warning
                          : c.muted,
                    ),
                  ),
                  onTap: () => saveBackup(context),
                ),
                SwitchListTile(
                  title: const Text('Protect with a password'),
                  subtitle: Text(
                    'A forgotten password cannot be reset.',
                    style: muted,
                  ),
                  value: s.passwordBackups,
                  onChanged: (v) => set(s.copyWith(passwordBackups: v)),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: const Text('Restore from a backup'),
                  onTap: () => restoreBackup(context),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.table_view_outlined),
                  title: const Text('Export as Excel (.xlsx)'),
                  subtitle: Text(
                    'Opens in Excel, LibreOffice and Google Sheets',
                    style: muted,
                  ),
                  enabled: state.entries.isNotEmpty,
                  onTap: () => exportXlsx(context),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Export as CSV'),
                  enabled: state.entries.isNotEmpty,
                  onTap: () => exportCsv(context),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.upload_file),
                  title: const Text('Import a spreadsheet'),
                  subtitle: Text('.xlsx or CSV', style: muted),
                  onTap: () => startImport(context),
                ),
              ],
            ),
          ),
          const SectionTitle('About'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$appName $appVersion',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Free and open source. Rates from Frankfurter.',
                    style: muted,
                  ),
                  if (state.updates != null) ...[
                    const SizedBox(height: 4),
                    UpdateStatusRow(updates: state.updates!),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (sourceCodeUrl.isNotEmpty)
                        TextButton(
                          onPressed: () => _open(sourceCodeUrl),
                          child: const Text('Source code'),
                        ),
                      TextButton(
                        onPressed: () => _open(licenceUrl),
                        child: const Text('Apache 2.0 licence'),
                      ),
                      TextButton(
                        onPressed: () => showLicensePage(
                          context: context,
                          applicationName: appName,
                          applicationVersion: appVersion,
                        ),
                        child: const Text('Open-source licences'),
                      ),
                      if (reportProblemUrl.isNotEmpty)
                        TextButton(
                          onPressed: () => _open(reportProblemUrl),
                          child: const Text('Report a problem'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// A setting with a row of choices under its title. The choices scroll
/// sideways on narrow screens.
class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 8),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
        ],
      ),
    );
  }
}
