import '../models/continue_watching.dart';
import '../models/episode.dart';

/// Local-only watch state — watched flags + resume positions, keyed by EPISODE
/// IDENTITY (series + anchored position), never by file path or player
/// session. No tracker, no sync, no network, no outbox (roadmap Stage 6).
abstract interface class WatchStateRepository {
  /// Persist an in-progress resume position for [episode].
  Future<void> saveProgress(
    Episode episode, {
    required Duration position,
    required Duration duration,
  });

  /// The PLAYBACK watched mark (the threshold crossed, or the episode ended).
  /// Marking watched clears the resume position (a finished episode leaves
  /// "Continue watching") and APPLIES even to an episode the user marked
  /// unwatched by hand — watching it through is the stronger statement, and
  /// the hand-set pin dissolves. An automatic UNWATCHED yields to a hand-set
  /// row (no caller sends one today).
  Future<void> setWatched(Episode episode, {required bool watched});

  /// MANUAL watched-override (the per-episode toggle). Beats the threshold's
  /// GUESS and survives metadata refresh/rescan; it does not beat the viewer
  /// actually watching the episode (see [setWatched]). Does NOT change the
  /// saved resume position (progress is untouched).
  Future<void> setWatchedManual(Episode episode, {required bool watched});

  /// Dismiss [episode] from "Continue watching" — removes its in-progress
  /// state without marking it watched.
  Future<void> clearProgress(Episode episode);

  /// In-progress episodes (resume > 0, not yet watched), most-recent first.
  Future<List<ContinueWatching>> continueWatching();
}
