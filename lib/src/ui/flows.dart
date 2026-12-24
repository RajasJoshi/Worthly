// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Backup, restore, export and import, started from Settings or the
/// welcome screen.
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../csv.dart';
import '../device.dart';
import '../import.dart';
import '../model.dart';
import '../money.dart';
import '../xlsx.dart';
import 'import_page.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> saveBackup(BuildContext context) async {
  final state = AppScope.read(context);
  final protect = state.settings.passwordBackups;
  String? password;
  if (protect) {
    password = await showDialog<String>(
      context: context,
      builder: (_) => const NewPasswordDialog(),
    );
    if (password == null || !context.mounted) return;
  }
  final data = state.data;
  final made = await _busy(context, 'Preparing the backup…', () async {
    final key = password == null ? null : await BackupKey.derive(password);
    final bytes = key == null
        ? encodePlain(data)
        : await encodeWithKey(data, key);
    // The restore check: open it as a restore would before saving it.
    return (bytes, await checkBackup(bytes, data, key: key));
  });
  if (made == null || !context.mounted) return;
  final (bytes, problem) = made;
  if (problem != null) {
    showSnack(
      context,
      "The backup didn't pass its check, so it wasn't saved. $problem",
    );
    return;
  }
  final saved = await _save(
    context,
    backupFileName(state.today, encrypted: password != null),
    bytes,
    mime: 'application/json',
  );
  if (!saved || !context.mounted) return;
  await state.markBackedUp();
  if (!context.mounted) return;
  showSnack(
    context,
    'Backup saved and checked. Keep a copy off this device, such as in '
    'Proton Drive.',
  );
}

/// Opens a backup file the user picks, asking for its password if it has
/// one. Null if they cancelled or it couldn't be opened, which is said.
Future<AppData?> _openBackup(BuildContext context, PickedFile file) async {
  final bool locked;
  try {
    locked = isEncrypted(file.bytes);
  } on BackupException catch (e) {
    showSnack(context, e.message);
    return null;
  }
  var wrong = false;
  while (true) {
    String? password;
    if (locked) {
      password = await showDialog<String>(
        context: context,
        builder: (_) => _PasswordDialog(wrong: wrong),
      );
      if (password == null || !context.mounted) return null;
    }
    try {
      return await _busy(
        context,
        'Opening the backup…',
        () => decodeBackup(file.bytes, password: password),
        rethrowErrors: true,
      );
    } on BackupException catch (e) {
      if (!context.mounted) return null;
      if (locked && e.wrongPassword) {
        wrong = true;
        continue;
      }
      showSnack(context, e.message);
      return null;
    }
  }
}

/// The restore check for any backup file, such as one from a cloud
/// drive: opens it the way a restore would and says what it holds,
/// without changing anything.
Future<void> checkBackupFile(BuildContext context) async {
  final state = AppScope.read(context);
  final file = await state.device.pickFile(const ['json']);
  if (file == null || !context.mounted) return;
  final backup = await _openBackup(context, file);
  if (backup == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => AppScope(
      state: state,
      child: _CheckedDialog(
        name: file.name,
        preview: state.previewRestore(backup),
        same: backupContent(backup) == backupContent(state.data),
      ),
    ),
  );
}

Future<void> restoreBackup(BuildContext context) async {
  final state = AppScope.read(context);
  final file = await state.device.pickFile(const ['json']);
  if (file == null || !context.mounted) return;
  final backup = await _openBackup(context, file);
  if (backup == null || !context.mounted) return;

  final preview = state.previewRestore(backup);
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => AppScope(
      state: state,
      child: _RestoreDialog(preview: preview),
    ),
  );
  if (yes != true || !context.mounted) return;
  await state.restore(backup);
  if (context.mounted) {
    showSnack(context, 'Restored ${backup.entries.length} entries.');
  }
}

Future<void> exportCsv(BuildContext context) async {
  final state = AppScope.read(context);
  final saved = await _save(
    context,
    'worthly-${formatIsoDate(state.today)}.csv',
    csvBytes(state.data),
    mime: 'text/csv',
  );
  if (saved && context.mounted) showSnack(context, 'Saved the CSV file.');
}

Future<void> exportXlsx(BuildContext context) async {
  final state = AppScope.read(context);
  final saved = await _save(
    context,
    'worthly-${formatIsoDate(state.today)}.xlsx',
    xlsxBytes(state.data),
    mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
  if (saved && context.mounted) showSnack(context, 'Saved the Excel file.');
}

/// Saves a file where the user picks. False when they cancel, or when the
/// file couldn't be written, which is then said in a message.
Future<bool> _save(
  BuildContext context,
  String name,
  Uint8List bytes, {
  required String mime,
}) async {
  try {
    return await AppScope.read(context).device
        .saveFile(name, bytes, mime: mime);
  } catch (_) {
    if (context.mounted) {
      showSnack(
        context,
        "Couldn't save $name. Try another folder, or check that there is "
        'space on the device.',
      );
    }
    return false;
  }
}

Future<void> startImport(BuildContext context) async {
  final state = AppScope.read(context);
  final file = await state.device.pickFile(const ['xlsx', 'csv']);
  if (file == null || !context.mounted) return;
  final ImportTable table;
  try {
    table = readTable(file.name, file.bytes);
  } on XlsxException catch (e) {
    showSnack(context, e.message);
    return;
  }
  if (table.rows.isEmpty) {
    showSnack(context, 'This file has no rows to import.');
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ImportPage(table: table, fileName: file.name),
    ),
  );
}

/// Runs [work] behind a small progress dialog.
Future<T?> _busy<T>(
  BuildContext context,
  String text,
  Future<T> Function() work, {
  bool rethrowErrors = false,
}) async {
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(text)),
        ],
      ),
    ),
  );
  try {
    return await work();
  } catch (e) {
    if (rethrowErrors) rethrow;
    if (context.mounted) showSnack(context, 'Something went wrong: $e');
    return null;
  } finally {
    nav.pop();
  }
}

/// Asks for a new password, twice. Pops with it, or null.
class NewPasswordDialog extends StatefulWidget {
  const NewPasswordDialog({
    super.key,
    this.title = 'Protect with a password',
    this.note,
    this.action = 'Save backup',
  });
  final String title;

  /// A line under the warning, if any.
  final String? note;
  final String action;

  @override
  State<NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<NewPasswordDialog> {
  final a = TextEditingController();
  final b = TextEditingController();
  String? error;

  @override
  void dispose() {
    a.dispose();
    b.dispose();
    super.dispose();
  }

  void _ok() {
    if (a.text.length < 8) {
      setState(() => error = 'Use at least 8 characters.');
    } else if (a.text != b.text) {
      setState(() => error = 'The two passwords are not the same.');
    } else {
      Navigator.pop(context, a.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.note != null) ...[
              Text(widget.note!),
              const SizedBox(height: 8),
            ],
            Text(
              'A forgotten password cannot be reset.',
              style: TextStyle(color: context.colors.warning),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: a,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: b,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Type it again',
                errorText: error,
              ),
              onSubmitted: (_) => _ok(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _ok, child: Text(widget.action)),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.wrong});
  final bool wrong;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final c = TextEditingController();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('This backup has a password'),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: c,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Password',
            errorText: widget.wrong ? 'That password is not right.' : null,
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, c.text),
          child: const Text('Open'),
        ),
      ],
    );
  }
}

class _RestoreDialog extends StatelessWidget {
  const _RestoreDialog({required this.preview});
  final RestorePreview preview;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lost = preview.willBeLost;
    String d(DateTime? x) => x == null ? '–' : formatDate(x);
    Widget row(String k, String v, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(k, style: TextStyle(color: c.muted)),
          ),
          Flexible(
            child: Text(
              v,
              textAlign: TextAlign.right,
              style: TextStyle(color: color),
            ),
          ),
        ],
      ),
    );
    return AlertDialog(
      title: const Text('Replace your data?'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row('Backup date', d(preview.backupMadeOn)),
            row(
              'Entries',
              '${preview.backupEntries} in backup · ${preview.currentEntries} here',
            ),
            row('Latest entry', d(preview.latestInBackup)),
            row(
              'Will be lost',
              lost.isEmpty
                  ? 'Nothing'
                  : lost.length == 1
                  ? 'The entry for ${formatDate(lost.first)}'
                  : '${lost.length} entries, latest ${formatDate(lost.last)}',
              color: lost.isEmpty ? null : c.loss,
            ),
            const SizedBox(height: 12),
            Text(
              'A copy of your current data is saved first.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Replace'),
        ),
      ],
    );
  }
}

class _CheckedDialog extends StatelessWidget {
  const _CheckedDialog({
    required this.name,
    required this.preview,
    required this.same,
  });
  final String name;
  final RestorePreview preview;
  final bool same;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lost = preview.willBeLost;
    final extra =
        preview.backupEntries - (preview.currentEntries - lost.length);
    String d(DateTime? x) => x == null ? '–' : formatDate(x);
    final String compared;
    if (same) {
      compared = 'The same as your data now.';
    } else if (lost.isEmpty && extra <= 0) {
      compared = 'Same entries as here, with some changes since.';
    } else {
      compared = [
        if (lost.isNotEmpty)
          lost.length == 1
              ? 'It lacks the entry for ${formatDate(lost.first)}.'
              : 'It lacks ${lost.length} entries you have here.',
        if (extra > 0)
          extra == 1
              ? 'It has 1 entry that is not here.'
              : 'It has $extra entries that are not here.',
      ].join(' ');
    }
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(k, style: TextStyle(color: c.muted)),
          ),
          Flexible(child: Text(v, textAlign: TextAlign.right)),
        ],
      ),
    );
    return AlertDialog(
      icon: Icon(Icons.verified_outlined, color: c.gain),
      title: const Text('This backup can be restored'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$name opened and read back without a problem.',
              style: TextStyle(color: c.muted),
            ),
            const SizedBox(height: 8),
            row('Backup date', d(preview.backupMadeOn)),
            row('Entries', '${preview.backupEntries}'),
            row('Latest entry', d(preview.latestInBackup)),
            row('Compared with now', compared),
            const SizedBox(height: 12),
            Text(
              'Nothing was changed. To bring it back, use Restore from a '
              'backup.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
