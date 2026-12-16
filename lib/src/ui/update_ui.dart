// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../money.dart';
import '../updates.dart';
import 'theme.dart';

/// A line at the top of the Log when a newer release is out.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key, required this.updates});
  final Updater updates;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final r = updates.release;
        if (r == null || !updates.showNotice) return const SizedBox.shrink();
        final c = context.colors;
        final downloading = updates.status == UpdateStatus.downloading;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: c.soft,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  Icon(Icons.system_update_outlined, color: c.chart),
                  const SizedBox(width: 12),
                  Expanded(
                    child: downloading
                        ? Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: DownloadProgress(
                              updates: updates,
                              label: 'Downloading Worthly ${r.version}',
                            ),
                          )
                        : Text('Worthly ${r.version} is out.'),
                  ),
                  TextButton(
                    onPressed: () => showUpdateDialog(context, updates),
                    child: Text(downloading ? 'Show' : "See what's new"),
                  ),
                  if (!downloading)
                    IconButton(
                      tooltip: 'Hide until Worthly opens again',
                      onPressed: updates.dismiss,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What the update check last found, with a button to check now or to see
/// the update. For the About card in Settings.
class UpdateStatusRow extends StatelessWidget {
  const UpdateStatusRow({super.key, required this.updates});
  final Updater updates;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final c = context.colors;
        final r = updates.release;
        final failed = updates.status == UpdateStatus.checkFailed;
        final text = switch (updates.status) {
          UpdateStatus.downloading when r != null =>
            'Downloading Worthly ${r.version}, '
                '${(updates.progress * 100).round()}%.',
          _ when r != null => 'Worthly ${r.version} is out.',
          UpdateStatus.checking => 'Checking for updates…',
          UpdateStatus.upToDate => 'You have the latest version.',
          UpdateStatus.checkFailed => updates.message ?? 'Could not check.',
          _ => 'Not checked for updates yet.',
        };
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(text, style: TextStyle(color: failed ? c.warning : c.muted)),
            if (r != null)
              TextButton(
                onPressed: () => showUpdateDialog(context, updates),
                child: const Text('See update'),
              )
            else
              TextButton(
                onPressed: updates.busy ? null : updates.check,
                child: const Text('Check now'),
              ),
          ],
        );
      },
    );
  }
}

Future<void> showUpdateDialog(BuildContext context, Updater updates) =>
    showDialog<void>(
      context: context,
      builder: (_) => _UpdateDialog(updates: updates),
    );

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.updates});
  final Updater updates;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final r = updates.release;
        if (r == null) {
          return AlertDialog(
            title: const Text('No update'),
            content: Text(updates.message ?? 'You have the latest version.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        }
        final c = context.colors;
        final notes = readNotes(r.notes);
        final status = updates.status;
        final downloading = status == UpdateStatus.downloading;
        final installs =
            updates.installsHere && r.assetFor(updates.platform!) != null;
        final released = r.publishedAt == null
            ? ''
            : ' It came out on ${formatDate(r.publishedAt!)}.';

        // While downloading, a tap outside or Back doesn't close it by
        // mistake. Hide closes it on purpose; the Log then shows progress.
        return PopScope(
          canPop: !downloading,
          child: AlertDialog(
            title: Text('Worthly ${r.version}'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'You have ${updates.current}.$released',
                      style: TextStyle(color: c.muted),
                    ),
                    // What's happening comes first, so long notes never
                    // push it out of sight.
                    if (downloading) ...[
                      const SizedBox(height: 16),
                      DownloadProgress(
                        updates: updates,
                        label: 'Downloading',
                        size: r.assetFor(updates.platform!)?.size,
                      ),
                    ],
                    if (status == UpdateStatus.installing) ...[
                      const SizedBox(height: 16),
                      Text(
                        "Confirm the update in Android's prompt. Worthly "
                        'closes while it installs. Your data stays.',
                      ),
                    ],
                    if (updates.message != null &&
                        !downloading &&
                        status != UpdateStatus.installing) ...[
                      const SizedBox(height: 16),
                      Text(
                        updates.message!,
                        style: TextStyle(
                          color: status == UpdateStatus.failed
                              ? c.loss
                              : c.warning,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (notes.isEmpty)
                      const Text('The release page lists what changed.')
                    else
                      for (final n in notes) _NoteView(n),
                  ],
                ),
              ),
            ),
            actions: downloading
                ? [
                    TextButton(
                      onPressed: updates.cancel,
                      child: const Text('Cancel download'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Hide'),
                    ),
                  ]
                : [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Not now'),
                    ),
                    if (installs)
                      TextButton(
                        onPressed: () =>
                            unawaited(updates.installer.openPage(r.page)),
                        child: const Text('Release page'),
                      ),
                    FilledButton(
                      onPressed: updates.busy
                          ? null
                          : () {
                              unawaited(updates.update());
                              if (!installs) Navigator.of(context).pop();
                            },
                      child: Text(
                        !installs
                            ? 'Download from GitHub'
                            : status == UpdateStatus.failed
                            ? 'Try again'
                            : 'Update',
                      ),
                    ),
                  ],
          ),
        );
      },
    );
  }
}

/// A download's progress bar with what it has done so far. Until the first
/// bytes arrive, the bar moves without a percentage.
class DownloadProgress extends StatelessWidget {
  const DownloadProgress({
    super.key,
    required this.updates,
    required this.label,
    this.size,
  });
  final Updater updates;
  final String label;

  /// The file's size in bytes, to say how much has arrived.
  final int? size;

  @override
  Widget build(BuildContext context) {
    final p = updates.progress;
    final percent = (p * 100).round();
    final bytes = size;
    final text = p <= 0
        ? '$label…'
        : bytes == null
        ? '$label, $percent%'
        : '$label, ${_mb(p * bytes)} of ${_mb(bytes.toDouble())} '
              '($percent%)';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: p > 0 ? p : null,
          semanticsLabel: label,
          semanticsValue: p > 0 ? '$percent%' : null,
        ),
      ],
    );
  }
}

String _mb(double bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

class _NoteView extends StatelessWidget {
  const _NoteView(this.line);
  final NoteLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return switch (line.kind) {
      NoteKind.heading => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(
          line.text,
          style: theme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      NoteKind.bullet => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('•  '),
            Expanded(child: Text(line.text)),
          ],
        ),
      ),
      NoteKind.paragraph => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(line.text),
      ),
    };
  }
}
