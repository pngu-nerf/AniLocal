import 'package:flutter/material.dart';

import '../../domain/watch_order.dart';

/// The words and icon for an [EpisodeAction], in ONE place: the card's strip
/// and the show page's header button read the same verb the same way.
///
/// Resume/Next name the DISPLAY number of the episode in hand (as the strip
/// always did); Fetch and Scan name the anchored position, which is the
/// number the ghost tiles show for an episode that is not here.
abstract final class EpisodeActionLabel {
  /// Short form for the card strip: "Next: Ep 4", "Fetch: Ep 5", "Scan".
  static String short(EpisodeAction a) => switch (a.verb) {
    ActionVerb.resume => 'Continue: Ep ${_number(a)}',
    ActionVerb.next => 'Next: Ep ${_number(a)}',
    ActionVerb.fetch => 'Fetch: Ep ${a.episode}',
    ActionVerb.scan => 'Scan',
    ActionVerb.fetching when a.cancelling => 'Cancelling…',
    ActionVerb.fetching =>
      a.progress == null ? 'Fetching…' : 'Fetching… ${a.progress}%',
  };

  /// Long form for the show page's header button: "Play next: Episode 4".
  static String long(EpisodeAction a) => switch (a.verb) {
    ActionVerb.resume => 'Continue: ${a.target?.displayTitle ?? _ep(a)}',
    ActionVerb.next => 'Play next: ${a.target?.displayTitle ?? _ep(a)}',
    ActionVerb.fetch => 'Fetch: ${_ep(a)}',
    ActionVerb.scan => 'Scan for the new files',
    ActionVerb.fetching when a.cancelling => 'Cancelling ${_ep(a)}…',
    ActionVerb.fetching =>
      a.progress == null
          ? 'Fetching ${_ep(a)}…'
          : 'Fetching ${_ep(a)}… ${a.progress}%',
  };

  /// The semantics label (screen readers).
  static String semantics(EpisodeAction a) => switch (a.verb) {
    ActionVerb.resume => 'Continue: ${_ep(a)}',
    ActionVerb.next => 'Play next: ${_ep(a)}',
    ActionVerb.fetch => 'Fetch: ${_ep(a)}',
    ActionVerb.scan => 'Scan for the new files',
    ActionVerb.fetching when a.cancelling => 'Cancelling ${_ep(a)}',
    ActionVerb.fetching => 'Fetching ${_ep(a)}. Press to cancel',
  };

  /// What a press on the FETCHING button does, for its tooltip and the
  /// card strip's hover label: the button that started the fetch stops it.
  static const String cancelHint = 'Cancel';

  /// The icon for [a] as it stands: a running fetch wears STOP (a press
  /// cancels it), and the hourglass once Cancel has been pressed.
  static IconData iconFor(EpisodeAction a) =>
      a.verb == ActionVerb.fetching && !a.cancelling
      ? Icons.stop_circle_outlined
      : icon(a.verb);

  static IconData icon(ActionVerb verb) => switch (verb) {
    ActionVerb.resume || ActionVerb.next => Icons.play_arrow,
    ActionVerb.fetch => Icons.file_download_outlined,
    ActionVerb.scan => Icons.sync,
    ActionVerb.fetching => Icons.hourglass_top,
  };

  static int _number(EpisodeAction a) => a.target?.number ?? a.episode;
  static String _ep(EpisodeAction a) => 'Episode ${a.episode}';
}
