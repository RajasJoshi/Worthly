// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../device.dart';
import '../model.dart';
import '../money.dart';
import '../reminders.dart';
import 'backup_ui.dart';
import 'flows.dart';
import 'goal_ui.dart';
import 'live_price_ui.dart';
import 'theme.dart';
import 'theme_settings.dart';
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
          if (state.livePricesAvailable) ...[
            const SectionTitle('Live prices'),
            const LivePriceSettings(),
          ],
          const SectionTitle('Goal'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Net worth goal'),
              subtitle: AmountText(
                state.data.goal == null
                    ? 'Not set. Pick an amount to aim for, and a date if you like.'
                    : goalSummary(Fmt(state), state.data.goal!),
                style: muted,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showGoalDialog(context),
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
                const ThemeChoices(),
                const Divider(),
                const _ReminderTile(),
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
                  if (state.updates!.installsHere)
                    SwitchListTile(
                      title: const Text('Download updates on Wi-Fi'),
                      subtitle: Text(
                        'Downloads a new version before you install it, so '
                        'installing is quick. Worthly always asks before it '
                        'installs.',
                        style: muted,
                      ),
                      value: s.checkForUpdates && s.downloadUpdates,
                      onChanged: s.checkForUpdates
                          ? (v) => set(s.copyWith(downloadUpdates: v))
                          : null,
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
                  onChanged: (v) => setBackupProtection(context, v),
                ),
                if (state.backups != null) ...[
                  const Divider(),
                  const AutoBackupTiles(),
                ],
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: const Text('Restore from a backup'),
                  onTap: () => restoreBackup(context),
                ),
                ListTile(
                  leading: const Icon(Icons.verified_outlined),
                  title: const Text('Check a backup file'),
                  subtitle: Text(
                    'Opens it as a restore would, without changing anything',
                    style: muted,
                  ),
                  onTap: () => checkBackupFile(context),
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
/// How often to be reminded to log, and whether notifications are
/// allowed.
class _ReminderTile extends StatelessWidget {
  const _ReminderTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final every = state.settings.reminder;
    final notifies = state.reminders?.supported ?? false;
    final blocked =
        notifies &&
        every != ReminderEvery.off &&
        state.notificationAccess == NotificationAccess.off;
    final String how;
    if (every == ReminderEvery.off) {
      how = 'Off.';
    } else if (notifies && !blocked) {
      how =
          '${every.label}. Sends a notification and shows a reminder in '
          'the app ${every.span} after your last entry.';
    } else {
      how =
          '${every.label}. Shows a reminder in the app ${every.span} after '
          'your last entry.';
    }
    return Column(
      children: [
        ListTile(
          title: const Text('Remind me to log'),
          subtitle: Text(how, style: TextStyle(color: c.muted)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final picked = await showDialog<ReminderEvery>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Remind me to log'),
                children: [
                  for (final r in ReminderEvery.values)
                    Semantics(
                      selected: r == every,
                      inMutuallyExclusiveGroup: true,
                      child: SimpleDialogOption(
                        onPressed: () => Navigator.pop(context, r),
                        child: Row(
                          spacing: 12,
                          children: [
                            Icon(
                              r == every
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: r == every ? c.gain : c.muted,
                            ),
                            Expanded(child: Text(r.label)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
            if (picked == null || picked == every) return;
            await state.setReminder(picked);
          },
        ),
        if (blocked)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Icon(Icons.notifications_off_outlined, color: c.warning),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Notifications are off for Worthly, so the reminder '
                    'only shows in the app.',
                    style: TextStyle(color: c.warning),
                  ),
                ),
                TextButton(
                  onPressed: state.allowNotifications,
                  child: const Text('Allow'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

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
