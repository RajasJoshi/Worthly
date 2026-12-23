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
                        : Text(
                            updates.status == UpdateStatus.ready
                                ? 'Worthly ${r.version} is ready to install.'
                                : 'Worthly ${r.version} is out.',
                          ),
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
          UpdateStatus.ready when r != null =>
            'Worthly ${r.version} is downloaded and ready to install.',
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

/// Asks whether to install the update, with what changed. On Android,
/// Install closes it and the overlay takes over.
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
        final asset = updates.installsHere
            ? r.assetFor(updates.platform!)
            : null;
        final installs = asset != null;
        final released = r.publishedAt == null
            ? ''
            : ' It came out on ${formatDate(r.publishedAt!)}.';
        final how = status == UpdateStatus.ready
            ? 'It is downloaded and checked.'
            : 'It downloads ${_mb(asset?.size.toDouble() ?? 0)} first.';

        return AlertDialog(
          title: Text(
            installs
                ? 'Install Worthly ${r.version}?'
                : 'Worthly ${r.version} is out',
          ),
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
                  if (installs) ...[
                    const SizedBox(height: 12),
                    Text(
                      status == UpdateStatus.downloading
                          ? 'Worthly pauses while it finishes the download '
                                'and installs. Your data stays.'
                          : '$how Worthly pauses while it installs. Your '
                                'data stays.',
                    ),
                  ],
                  // What's happening comes first, so long notes never
                  // push it out of sight.
                  if (status == UpdateStatus.downloading) ...[
                    const SizedBox(height: 16),
                    DownloadProgress(
                      updates: updates,
                      label: 'Downloading',
                      size: asset?.size,
                    ),
                  ],
                  if (updates.message != null &&
                      status != UpdateStatus.downloading) ...[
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Not now'),
            ),
            if (installs)
              TextButton(
                onPressed: () => unawaited(updates.installer.openPage(r.page)),
                child: const Text('Release page'),
              ),
            FilledButton(
              onPressed:
                  status == UpdateStatus.checking ||
                      status == UpdateStatus.installing
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      unawaited(updates.update());
                    },
              child: Text(
                !installs
                    ? 'Download from GitHub'
                    : status == UpdateStatus.failed
                    ? 'Try again'
                    : 'Install',
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Watches the updater for the screens underneath it. On Android it asks
/// in a pop-up when a new version is out, once the screen is in front, and
/// covers the app with [UpdateOverlay] once the user says yes.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.updates, required this.child});
  final Updater updates;
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

/// Whether an updater's overlay is open. Kept outside the gate, which goes
/// away when the app locks while the overlay stays.
final _overlayOpen = Expando<bool>();

class _UpdateGateState extends State<UpdateGate> {
  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(UpdateGate old) {
    super.didUpdateWidget(old);
    if (old.updates != widget.updates) {
      old.updates.removeListener(_changed);
      widget.updates.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.updates.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _act());
  }

  void _act() {
    if (!mounted) return;
    final u = widget.updates;
    final open = _overlayOpen[u] ?? false;
    if (u.pausing && !open) {
      _overlayOpen[u] = true;
      unawaited(
        Navigator.of(context, rootNavigator: true)
            .push(UpdateOverlay.route(u))
            .whenComplete(() => _overlayOpen[u] = false),
      );
      return;
    }
    // Asks only over the main screens, not over an entry being typed or
    // another dialog. Coming back to them builds the gate again.
    final front = ModalRoute.of(context)?.isCurrent ?? true;
    if (u.shouldAsk && front && !open) {
      u.markAsked();
      unawaited(showUpdateDialog(context, u));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Depends on whether this route is in front, so returning to it runs
    // the check again.
    if (ModalRoute.of(context)?.isCurrent ?? false) _changed();
    return widget.child;
  }
}

/// Covers the whole app while an update the user said yes to downloads,
/// is checked and waits on Android's update dialog. Nothing underneath
/// can be touched, and Back does nothing. It closes itself when the user
/// cancels Android's dialog, and offers Close after a failure.
class UpdateOverlay extends StatefulWidget {
  const UpdateOverlay({super.key, required this.updates});
  final Updater updates;

  static Route<void> route(Updater updates) => PageRouteBuilder<void>(
    opaque: true,
    pageBuilder: (_, _, _) => UpdateOverlay(updates: updates),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );

  @override
  State<UpdateOverlay> createState() => _UpdateOverlayState();
}

class _UpdateOverlayState extends State<UpdateOverlay> {
  /// Android closes Worthly within seconds of the user confirming the
  /// update, and reports a cancel. If neither happened after this long,
  /// or shortly after Android's dialog went away, Close appears, in case
  /// Android didn't say how the dialog ended.
  static const _stuckAfter = Duration(seconds: 30);
  static const _afterDialog = Duration(seconds: 3);
  Timer? _stuck;
  bool _showClose = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_changed);
    _lifecycle = AppLifecycleListener(onResume: _dialogGone);
    _changed();
  }

  void _dialogGone() {
    if (widget.updates.status != UpdateStatus.installing) return;
    _stuck?.cancel();
    _stuck = Timer(_afterDialog, () {
      if (mounted) setState(() => _showClose = true);
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stuck?.cancel();
    widget.updates.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final u = widget.updates;
    if (u.status == UpdateStatus.installing) {
      _stuck ??= Timer(_stuckAfter, () {
        if (mounted) setState(() => _showClose = true);
      });
    } else {
      _stuck?.cancel();
      _stuck = null;
      _showClose = false;
    }
    if (!u.pausing && mounted) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.updates,
            builder: (context, _) => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _content(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final u = widget.updates;
    final c = context.colors;
    final r = u.release;
    final version = r == null ? 'the new version' : 'Worthly ${r.version}';
    final title = Theme.of(context).textTheme.titleLarge;
    final (
      String heading,
      Widget body,
      List<Widget> actions,
    ) = switch (u.status) {
      UpdateStatus.downloading => (
        'Updating to $version',
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DownloadProgress(
              updates: u,
              label: 'Downloading',
              size: r?.assetFor(u.platform!)?.size,
            ),
            const SizedBox(height: 12),
            Text(
              "It's checked against the release's checksum before it "
              'installs. Your data stays.',
              style: TextStyle(color: c.muted),
            ),
          ],
        ),
        [TextButton(onPressed: u.cancel, child: const Text('Cancel'))],
      ),
      UpdateStatus.installing => (
        'Installing $version',
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LinearProgressIndicator(semanticsLabel: 'Installing'),
            const SizedBox(height: 12),
            const Text(
              "Confirm the update in Android's dialog. Worthly closes while "
              'it installs, and a notification says when it is done.',
            ),
          ],
        ),
        [
          if (_showClose)
            TextButton(onPressed: u.closeOverlay, child: const Text('Close')),
        ],
      ),
      UpdateStatus.needsPermission => (
        'Allow Worthly to install apps',
        Text(
          u.message ??
              'Allow it in the settings that opened, then come back. The '
                  'update installs then.',
        ),
        [TextButton(onPressed: u.closeOverlay, child: const Text('Cancel'))],
      ),
      _ => (
        'The update was not installed',
        Text(
          u.message ?? 'Something went wrong.',
          style: TextStyle(color: c.loss),
        ),
        [TextButton(onPressed: u.closeOverlay, child: const Text('Close'))],
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.system_update_outlined, size: 40, color: c.chart),
          const SizedBox(height: 16),
          Text(heading, style: title),
          const SizedBox(height: 16),
          body,
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(spacing: 8, children: actions),
          ),
        ],
      ),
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
