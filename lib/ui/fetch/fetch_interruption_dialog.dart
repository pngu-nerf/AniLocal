import 'package:flutter/material.dart';

import '../theme/xp_widgets.dart';
import '../widgets/xp_dialog.dart';

/// Why a fetch paused to ask.
enum FetchInterruption {
  /// Several episodes in a row failed (a bundle; slice 2). An old show can
  /// have a string of bad episodes with good ones after, so the user decides.
  consecutiveFailures,

  /// The destination folder's drive went away mid-run. The run was stopped;
  /// reconnect, then retry.
  destinationDisconnected,
}

enum FetchInterruptionChoice { retry, abort }

/// ONE interruption dialog for both reasons — the body differs, the shape
/// does not. A plain `showDialog`, so the modal-depth observer counts it and
/// it shows over a fullscreen player with Escape yielding to it. Abort is the
/// lit (safe) button.
Future<FetchInterruptionChoice> showFetchInterruption(
  BuildContext context,
  FetchInterruption reason, {
  int failures = 0,
}) async {
  final (title, body, retryLabel) = switch (reason) {
    FetchInterruption.destinationDisconnected => (
      'The destination is not connected',
      'The folder fetched files land in went away, so the fetch was '
          'stopped. Reconnect the drive, then try again.',
      'Retry',
    ),
    FetchInterruption.consecutiveFailures => (
      '$failures fetches in a row failed',
      'The script failed for $failures episodes running. Keep going with '
          'the rest, or stop here? The report lists each failure.',
      'Keep going',
    ),
  };
  final answer = await showDialog<FetchInterruptionChoice>(
    context: context,
    builder: (ctx) => XpDialog(
      title: title,
      content: Text(body),
      actions: [
        XpButton(
          lit: true,
          label: 'Stop',
          onPressed: () => Navigator.of(ctx).pop(FetchInterruptionChoice.abort),
        ),
        XpButton(
          label: retryLabel,
          onPressed: () => Navigator.of(ctx).pop(FetchInterruptionChoice.retry),
        ),
      ],
    ),
  );
  return answer ?? FetchInterruptionChoice.abort;
}
