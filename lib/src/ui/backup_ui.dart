// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// The automatic backup settings, and what they say about the last
/// backup.
library;

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../auto_backup.dart';
import '../money.dart';
import 'flows.dart';
import 'theme.dart';
import 'widgets.dart';

/// "26 Dec 2026 at 10:42".
String formatWhen(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${formatDate(l)} at ${two(l.hour)}:${two(l.minute)}';
}

/// One line on how automatic backups stand.
String autoBackupSummary(AppState state) {
  final s = state.settings;
  final folder = s.backupFolder;
  if (!s.autoBackup || folder == null) {
    return 'After each change, saves a backup to a folder you pick and reads '
        'it back to check it. Pick a folder your cloud drive syncs to keep a '
        'copy off this device.';
  }
  final status = s.backupStatus;
  if (status == null) return 'Backing up to ${folder.name}…';
  if (!status.ok) return status.problem!;
  final locked = status.file?.contains('.locked.') ?? false;
  return 'Last backup ${formatWhen(status.at)} in ${folder.name}, checked: '
      'it opens and matches your data.'
      '${locked ? ' Locked with your password.' : ''}';
}

/// What can't be picked as a folder here, said where the folder is
/// chosen. Proton Drive's Android app can't be picked as a folder, and it
/// has no sync folder on Linux yet.
String? folderNote(TargetPlatform platform) => switch (platform) {
  TargetPlatform.android =>
    "Proton Drive can't be picked as a folder on Android. Pick a folder on "
        'the phone, and save a backup file to Proton Drive by hand now and '
        'then.',
  TargetPlatform.linux =>
    'Proton Drive has no sync folder on Linux yet. A folder that rclone or '
        "Proton's command-line app copies works.",
  _ => null,
};

class AutoBackupTiles extends StatelessWidget {
  const AutoBackupTiles({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final s = state.settings;
    final on = state.autoBackupOn;
    final problem = on && !(s.backupStatus?.ok ?? true);
    final note = folderNote(Theme.of(context).platform);
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.cloud_sync_outlined),
          title: const Text('Back up automatically'),
          subtitle: Text(
            autoBackupSummary(state),
            style: TextStyle(color: problem ? c.warning : c.muted),
          ),
          value: on,
          onChanged: (v) =>
              v ? turnOnAutoBackup(context) : state.setAutoBackup(false),
        ),
        if (s.backupFolder != null && s.autoBackup)
          ListTile(
            leading: const SizedBox(width: 24),
            title: Text('Folder: ${s.backupFolder!.name}'),
            trailing: Wrap(
              spacing: 4,
              children: [
                if (problem)
                  TextButton(
                    onPressed: () => backUpNowAndSay(context),
                    child: const Text('Try again'),
                  ),
                TextButton(
                  onPressed: () => turnOnAutoBackup(context, newFolder: true),
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(note, style: TextStyle(color: c.muted, fontSize: 13)),
            ),
          ),
      ],
    );
  }
}

/// Turns automatic backups on: picks a folder unless one is kept, asks
/// for a password if backups are protected, then makes and checks the
/// first backup.
Future<void> turnOnAutoBackup(
  BuildContext context, {
  bool newFolder = false,
}) async {
  final state = AppScope.read(context);
  final b = state.backups;
  if (b == null) return;
  var folder = newFolder ? null : state.settings.backupFolder;
  if (folder == null) {
    try {
      folder = await b.folders.pick();
    } on BackupFolderException catch (e) {
      if (context.mounted) showSnack(context, e.message);
      return;
    } catch (_) {
      if (context.mounted) showSnack(context, "Couldn't open that folder.");
      return;
    }
    if (folder == null || !context.mounted) return;
  }
  // Changing the folder of running backups keeps their password.
  if (!(newFolder && state.autoBackupOn)) {
    String? password;
    if (state.settings.passwordBackups) {
      password = await showDialog<String>(
        context: context,
        builder: (_) => const NewPasswordDialog(
          title: 'Lock automatic backups',
          note:
              'Worthly keeps a key made from this password on this device, '
              "so it won't ask each time. Restoring a backup on another "
              'device takes the password.',
          action: 'Turn on',
        ),
      );
      if (password == null || !context.mounted) return;
    }
    await state.setBackupPassword(password);
    if (!context.mounted) return;
  }
  final status = await state.setAutoBackup(true, folder: folder);
  if (!context.mounted || status == null) return;
  showSnack(
    context,
    status.ok
        ? 'Backed up to ${folder.name} and checked.'
        : 'Automatic backups are on, but the first one failed. '
              '${status.problem}',
  );
}

/// Turns password protection of backups on or off. With automatic
/// backups on, turning it on asks for the password they will use.
Future<void> setBackupProtection(BuildContext context, bool on) async {
  final state = AppScope.read(context);
  if (on && state.autoBackupOn) {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const NewPasswordDialog(
        title: 'Lock automatic backups',
        note:
            'From now on, automatic backups are locked with this password. '
            'Ones made before stay as they are.',
        action: 'Lock them',
      ),
    );
    if (password == null || !context.mounted) return;
    await state.setBackupPassword(password);
  } else if (!on) {
    await state.setBackupPassword(null);
  }
  await state.updateSettings(state.settings.copyWith(passwordBackups: on));
  if (state.autoBackupOn) await state.backUpNow();
}

Future<void> backUpNowAndSay(BuildContext context) async {
  final state = AppScope.read(context);
  final status = await state.backUpNow();
  if (!context.mounted || status == null) return;
  showSnack(context, status.ok ? 'Backed up and checked.' : status.problem!);
}

/// Shown on the Log when the last automatic backup failed.
class BackupProblemNotice extends StatelessWidget {
  const BackupProblemNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final problem = state.autoBackupProblem;
    if (problem == null) return const SizedBox.shrink();
    final c = context.colors;
    return Card(
      color: c.warning.withValues(alpha: 0.08),
      child: ListTile(
        leading: Icon(Icons.cloud_off_outlined, color: c.warning),
        title: const Text("The automatic backup didn't work"),
        subtitle: Text(problem),
        trailing: TextButton(
          onPressed: () => backUpNowAndSay(context),
          child: const Text('Try again'),
        ),
      ),
    );
  }
}
