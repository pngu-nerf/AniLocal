import '../models/episode.dart';
import '../models/next_result.dart';

/// The single source of "what's next" (the "Up Next" feature) for the PLAYER,
/// and the watch-state fact the per-show action rule (`episodeActionFor` in
/// `watch_order.dart`) is built on. Cache-backed (seam #2); never touches the
/// network.
abstract interface class WatchOrderRepository {
  /// What plays after [current]. Today: the next anchored episode in the SAME
  /// series, else [NoNextEpisode]. The [NoNextEpisode] at a season boundary is
  /// the correct end-of-season answer now AND the deliberate seam where
  /// cross-season slots in later (follow the AniList SEQUEL relation here) —
  /// not unfinished work.
  Future<NextResult> nextEpisode(Episode current);

  /// The furthest WATCHED anchored position of one show, from its watch-state
  /// rows — null when nothing is watched. Watch rows outlive a deleted file,
  /// so a viewer who clears watched episodes off the disk still has a "next".
  /// The library gets the same fact for every show at once from
  /// `LibraryRepository.snapshot()`; this is the show page's single-show read.
  Future<int?> furthestWatched(int seriesId);
}
