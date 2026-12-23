import 'package:equatable/equatable.dart';

import 'missing_episodes.dart';
import 'models/episode.dart';
import 'models/episode_slot.dart';
import 'models/fetch_state.dart';
import 'models/series.dart';
import 'watch_progress.dart';

/// What the ONE per-show action button offers.
enum ActionVerb {
  /// The next episode is in the library and part-watched: pick it back up.
  /// (Labelled "Continue"; `continue` is a reserved word.)
  resume,

  /// The next episode is in the library and unstarted.
  next,

  /// The next episode is MISSING and a Fetch script is ready to go get it.
  fetch,

  /// Files arrived for this episode from a fetch but have not been scanned:
  /// the app does not claim what they are — it offers the one action that
  /// settles it.
  scan,

  /// A fetch for exactly this episode is running right now.
  fetching,
}

/// The one action a show's card (and the show page's header) offers: a verb
/// and the anchored episode it applies to. Data, never a widget — the strip
/// that renders it cannot be filled with anything these fields cannot say.
class EpisodeAction extends Equatable {
  const EpisodeAction({
    required this.verb,
    required this.episode,
    this.target,
    this.progress,
    this.cancelling = false,
  });

  final ActionVerb verb;

  /// The anchored (AniList-faithful) position the verb applies to.
  final int episode;

  /// The in-library episode for [ActionVerb.resume] / [ActionVerb.next];
  /// null for the verbs about an episode that is not here.
  final Episode? target;

  /// 0–100 while [ActionVerb.fetching], when the script reported it.
  final int? progress;

  /// While [ActionVerb.fetching]: Cancel was pressed and the script is being
  /// stopped — the label says so and nothing is offered.
  final bool cancelling;

  @override
  List<Object?> get props => [verb, episode, target, progress, cancelling];
}

/// The furthest WATCHED anchored position among [marks], or null when nothing
/// is watched. Shared by the repository (over watch_state rows — which survive
/// a deleted file, so a show whose watched episodes were cleared off the disk
/// still knows where the viewer is) and by tests.
int? furthestWatchedOf(Iterable<({int anchored, bool watched})> marks) {
  int? furthest;
  for (final m in marks) {
    if (!m.watched) continue;
    if (furthest == null || m.anchored > furthest) furthest = m.anchored;
  }
  return furthest;
}

/// The show page's STANDING Fetch: the lowest missing episode past the
/// furthest watched one (past nothing when nothing is watched), skipping
/// positions whose files arrived unscanned. The card never shows this — its
/// one block follows [episodeActionFor] — but the show page is Fetch's
/// permanent home (decided 2026-10-28), so beside Continue/Next, or alone when
/// the block is empty, the next missing episode is one press away there.
/// Null when nothing is missing or the show is not a real, identified one.
int? nextMissingEpisode({
  required Series series,
  required int? furthestWatched,
  required List<Episode> present,
  required Set<int> hidden,
  Set<int> arrivedUnscanned = const {},
}) {
  if (series.pending || series.seriesId <= 0) return null;
  final slots = computeEpisodeSlots(
    present: present,
    hidden: hidden,
    episodeCount: series.episodeCount,
    airedThrough: null,
  );
  final floor = furthestWatched ?? 0;
  for (final s in slots) {
    if (s.status != EpisodeStatus.missing) continue;
    if (s.number <= floor || arrivedUnscanned.contains(s.number)) continue;
    return s.number;
  }
  return null;
}

/// THE rule for a show's action button, in one place, so the card and the
/// show page can never disagree about what is next.
///
/// Inputs: [furthestWatched] comes from watch_state rows (not from the files
/// present — a space-limited viewer deletes watched episodes); [present] is
/// the show's in-library episodes; [hidden] the positions the viewer hid.
///
/// The rule:
///  1. Candidate `n` = furthest watched + 1. With nothing watched yet, a
///     part-watched episode (lowest anchored) is the candidate — a viewer
///     mid-way through episode 1 is not "unstarted".
///  2. `n` present → [ActionVerb.resume] if it has a resume point
///     (`hasResumePoint`: not zero, not at the credits), else
///     [ActionVerb.next]. Hidden is NOT consulted for a present episode (you
///     cannot hide an episode you have; a file that later appears for a hidden
///     position still plays as next).
///  3. `n` absent → only when the missing-episodes rule calls it MISSING
///     (never past the highest owned episode when the count is unknown; never
///     a hidden position; NO airing gate — sources can be wrong, so a viewer
///     who has the file is never blocked): [ActionVerb.fetching] while a fetch
///     for exactly this episode runs (a press on it cancels) ›
///     [ActionVerb.scan] when files for it arrived unscanned ›
///     [ActionVerb.fetch] when a script is ready and the show is a real,
///     identified one › otherwise nothing.
EpisodeAction? episodeActionFor({
  required Series series,
  required int? furthestWatched,
  required List<Episode> present,
  required Set<int> hidden,
  bool fetchReady = false,
  FetchState fetchState = const FetchIdle(),
  Set<int> arrivedUnscanned = const {},
}) {
  final byAnchored = <int, Episode>{
    for (final e in present) e.anchoredNumber: e,
  };

  final int n;
  if (furthestWatched == null) {
    Episode? inProgress;
    for (final e in present) {
      if (e.watched || !hasResumePoint(e.resumePosition, e.duration)) {
        continue;
      }
      if (inProgress == null || e.anchoredNumber < inProgress.anchoredNumber) {
        inProgress = e;
      }
    }
    if (inProgress == null) return null;
    return EpisodeAction(
      verb: ActionVerb.resume,
      episode: inProgress.anchoredNumber,
      target: inProgress,
    );
  } else {
    n = furthestWatched + 1;
  }

  final here = byAnchored[n];
  if (here != null) {
    if (here.watched) return null; // cannot happen: n is past the furthest
    return EpisodeAction(
      verb: hasResumePoint(here.resumePosition, here.duration)
          ? ActionVerb.resume
          : ActionVerb.next,
      episode: n,
      target: here,
    );
  }

  // Absent. The SAME missing-episodes rule the ghost tiles use decides whether
  // this position is a gap at all — with no airing cap, by decision.
  final slots = computeEpisodeSlots(
    present: present,
    hidden: hidden,
    episodeCount: series.episodeCount,
    airedThrough: null,
  );
  EpisodeSlot? slot;
  for (final s in slots) {
    if (s.number == n) {
      slot = s;
      break;
    }
  }
  if (slot == null || slot.status != EpisodeStatus.missing) return null;

  // A Test run borrows a show id (it has to name one in the facts): it is
  // nobody's episode, so no card claims it — or could cancel it.
  if (fetchState case FetchRunning(
    :final progress,
    :final cancelling,
    dryRun: false,
  ) when fetchState.isFor(series.seriesId, n)) {
    return EpisodeAction(
      verb: ActionVerb.fetching,
      episode: n,
      progress: progress,
      cancelling: cancelling,
    );
  }
  if (arrivedUnscanned.contains(n)) {
    return EpisodeAction(verb: ActionVerb.scan, episode: n);
  }
  if (fetchReady && !series.pending && series.seriesId > 0) {
    return EpisodeAction(verb: ActionVerb.fetch, episode: n);
  }
  return null;
}
