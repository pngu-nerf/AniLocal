import 'dart:io';

import 'package:flutter/material.dart';

import '../../diagnostics/diagnostics.dart';
import '../../domain/models/cache_footprint.dart' show formatBytes;
import '../../domain/models/fetch_outcome.dart';
import '../../domain/models/fetch_report.dart';
import '../theme/xp_tokens.dart';
import '../theme/xp_widgets.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/fetch_output_view.dart';
import '../widgets/guarded.dart';
import '../widgets/notices.dart';
import '../widgets/xp_banner.dart';
import '../widgets/xp_dialog.dart';

/// The end-of-run report: what each run did, every file that ARRIVED in the
/// destination (the app's own before/after listing, not the script's word),
/// loudly flagged when it is not a video, with Reveal and Delete per file;
/// files the script REWROTE listed but never deletable; the script's output
/// with its warning. The way out depends on what there is to scan: with
/// nothing arrived (a cancel that got nowhere, a failed run) only "Close";
/// with arrivals "Scan and close" (returns true) beside "Close without
/// scanning" (false) — Scan lit only when the run completed, because a file
/// a stopped script left behind may be truncated and a scan would file it as
/// the episode on its name alone.
///
/// Where a file was SORTED is unknown here — only a scan knows — so the
/// report never claims a file is the episode that was asked for. That
/// answer, and the Match door, live in Settings › Scripts › Last run after
/// the scan.
Future<bool> showFetchReport(
  BuildContext context,
  FetchReport report, {
  required bool muteNonVideo,

  /// The file the player has open right now, if any: Delete refuses it.
  String? openFile,

  /// Told when a file was deleted from the report, so the caller can drop it
  /// from the remembered report too.
  void Function(String path)? onDeleted,
}) async {
  final scan = await showDialog<bool>(
    context: context,
    builder: (ctx) => _FetchReportDialog(
      report: report,
      muteNonVideo: muteNonVideo,
      openFile: openFile,
      onDeleted: onDeleted,
    ),
  );
  return scan ?? false;
}

class _FetchReportDialog extends StatefulWidget {
  const _FetchReportDialog({
    required this.report,
    required this.muteNonVideo,
    required this.openFile,
    required this.onDeleted,
  });

  final FetchReport report;
  final bool muteNonVideo;
  final String? openFile;
  final void Function(String path)? onDeleted;

  @override
  State<_FetchReportDialog> createState() => _FetchReportDialogState();
}

class _FetchReportDialogState extends State<_FetchReportDialog> {
  /// Files deleted from this dialog, so their rows go without re-reading.
  final Set<String> _deleted = {};

  Future<void> _delete(ArrivedFile file) async {
    final ok = await confirmAction(
      context,
      title: 'Delete this file?',
      body:
          '${file.path}\n${formatBytes(file.size)}\n\n'
          'It arrived during this fetch and is removed from disk. Nothing '
          'else is touched.',
      confirmLabel: 'Delete file',
    );
    if (!ok || !mounted) return;
    await guarded(
      'delete fetched file',
      () async {
        await File(file.path).delete();
        if (!mounted) return;
        setState(() => _deleted.add(file.path));
        widget.onDeleted?.call(file.path);
      },
      onError: (e) {
        if (mounted) showFailure(context, "Couldn't delete it.", e);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final arrived = [
      for (final f in report.arrived)
        if (!_deleted.contains(f.path)) f,
    ];
    final nonVideo = widget.muteNonVideo
        ? const <ArrivedFile>[]
        : [
            for (final f in arrived)
              if (!f.isVideo) f,
          ];
    final succeeded = report.runs.every((r) => r.outcome.succeeded);
    final stopped = report.runs.any((r) => r.outcome.cancelled);
    return XpDialog(
      title: 'Fetch finished',
      maxWidth: 640,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 440),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (nonVideo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: Xp.spaceS),
                  child: XpBanner(
                    icon: Icons.warning_amber_rounded,
                    iconColor: Xp.error,
                    message:
                        '${nonVideo.length} file(s) arrived that are not '
                        'video or subtitles. Check them below.',
                  ),
                ),
              for (final run in report.runs) ...[
                Text(
                  '${run.seriesTitle} · Episode ${run.episode}',
                  style: const TextStyle(
                    color: Xp.text,
                    fontSize: Xp.fontSizeBody,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _outcomeLine(run.outcome),
                  style: TextStyle(
                    color: run.outcome.succeeded ? Xp.textDim : Xp.error,
                    fontSize: Xp.fontSizeCaption,
                  ),
                ),
                const SizedBox(height: Xp.spaceS),
              ],
              if (arrived.isEmpty)
                const Text(
                  'Nothing new arrived in the destination.',
                  style: TextStyle(
                    color: Xp.textDim,
                    fontSize: Xp.fontSizeBody,
                  ),
                )
              else ...[
                const Text(
                  'Arrived',
                  style: TextStyle(
                    color: Xp.text,
                    fontSize: Xp.fontSizeBody,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (stopped)
                  const Text(
                    'The run was stopped before it finished — these files '
                    'may be incomplete. Check or delete them before scanning.',
                    style: TextStyle(
                      color: Xp.error,
                      fontSize: Xp.fontSizeCaption,
                    ),
                  ),
                for (final f in arrived) _fileRow(f),
              ],
              if (report.modified.isNotEmpty) ...[
                const SizedBox(height: Xp.spaceS),
                const Text(
                  'Changed (already there — not the script\'s to delete)',
                  style: TextStyle(
                    color: Xp.text,
                    fontSize: Xp.fontSizeBody,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                for (final f in report.modified)
                  Text(
                    f.path,
                    style: const TextStyle(
                      color: Xp.textDim,
                      fontSize: Xp.fontSizeCaption,
                    ),
                  ),
              ],
              const SizedBox(height: Xp.spaceM),
              FetchOutputView(
                lines: [
                  for (final run in report.runs) ...[
                    ...run.outcome.stdoutTail,
                    ...run.outcome.stderrTail,
                  ],
                ],
                partial: report.runs.any((r) => r.outcome.tailsPartial),
              ),
            ],
          ),
        ),
      ),
      actions: [
        XpButton(
          lit: arrived.isEmpty || !succeeded,
          label: arrived.isEmpty ? 'Close' : 'Close without scanning',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        // Only with something to scan; lit only when the run completed.
        if (arrived.isNotEmpty)
          XpButton(
            lit: succeeded,
            icon: Icons.sync,
            label: 'Scan and close',
            onPressed: () => Navigator.of(context).pop(true),
          ),
      ],
    );
  }

  static String _outcomeLine(FetchOutcome o) {
    if (o.failure != null) return 'Did not start: ${o.failure}.';
    if (o.cancelled) return 'Cancelled after ${o.duration.inSeconds}s.';
    return 'Exit ${o.exitCode} after ${o.duration.inSeconds}s.';
  }

  Widget _fileRow(ArrivedFile f) {
    final playing = f.path == widget.openFile;
    final name = f.path.split('/').last;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            f.isVideo ? Icons.movie_outlined : Icons.warning_amber_rounded,
            size: 16,
            color: f.isVideo ? Xp.textDim : Xp.error,
          ),
          const SizedBox(width: Xp.spaceXs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.isVideo ? name : '$name — not a video',
                  style: TextStyle(
                    color: f.isVideo ? Xp.text : Xp.error,
                    fontSize: Xp.fontSizeBody,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${f.path} · ${formatBytes(f.size)}',
                  style: const TextStyle(
                    color: Xp.textDim,
                    fontSize: Xp.fontSizeCaption,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          XpButton(
            dense: true,
            icon: Icons.folder_open_outlined,
            tooltip: 'Reveal',
            onPressed: () => fireAndForget(
              'reveal fetched file',
              () => Diagnostics.revealPath(f.path),
            ),
          ),
          const SizedBox(width: 4),
          XpButton(
            dense: true,
            icon: Icons.delete_outline,
            tooltip: playing ? 'Playing now — stop it first' : 'Delete',
            onPressed: playing ? null : () => _delete(f),
          ),
        ],
      ),
    );
  }
}
