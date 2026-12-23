import 'package:anilocal/domain/models/episode.dart';
import 'package:anilocal/domain/models/fetch_state.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:anilocal/domain/watch_order.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ONE rule behind a show's action button (`episodeActionFor`), branch by
/// branch. The card and the show page both call it, so this is where "what
/// is next" is pinned — not in either screen.

Series _show({int id = 7, int? count = 12, bool pending = false}) => Series(
  seriesId: id,
  titles: const Titles(romaji: 'Dragon Ball'),
  episodeCount: count,
  pending: pending,
);

Episode _ep(
  int n, {
  bool watched = false,
  Duration resume = Duration.zero,
  Duration duration = Duration.zero,
  int? display,
}) => Episode(
  number: display ?? n,
  fileRef: '/tmp/ep$n.mkv',
  seriesId: 7,
  anchoredNumber: n,
  watched: watched,
  resumePosition: resume,
  duration: duration,
);

EpisodeAction? _act(
  List<Episode> present, {
  int? furthest,
  Series? series,
  Set<int> hidden = const {},
  bool fetchReady = false,
  FetchState state = const FetchIdle(),
  Set<int> arrived = const {},
}) => episodeActionFor(
  series: series ?? _show(),
  furthestWatched: furthest,
  present: present,
  hidden: hidden,
  fetchReady: fetchReady,
  fetchState: state,
  arrivedUnscanned: arrived,
);

void main() {
  group('nextMissingEpisode (the show page\'s standing Fetch)', () {
    int? next(
      List<Episode> present, {
      int? furthest,
      Series? series,
      Set<int> hidden = const {},
      Set<int> arrived = const {},
    }) => nextMissingEpisode(
      series: series ?? _show(),
      furthestWatched: furthest,
      present: present,
      hidden: hidden,
      arrivedUnscanned: arrived,
    );

    test('nothing watched: the lowest missing episode', () {
      expect(next([_ep(1), _ep(2)]), 3);
      expect(next([_ep(2)]), 1, reason: 'a gap before the first owned one');
    });
    test('past the furthest watched, skipping hidden and arrived', () {
      final eps = [_ep(1, watched: true), _ep(2, watched: true), _ep(4)];
      expect(next(eps, furthest: 2), 3);
      expect(next(eps, furthest: 2, hidden: {3}), 5);
      expect(next(eps, furthest: 2, arrived: {3}), 5);
    });
    test('nothing missing, an unknown count past the highest owned, or a '
        'placeholder show: nothing', () {
      expect(next([for (var i = 1; i <= 12; i++) _ep(i)]), isNull);
      expect(next([_ep(1), _ep(2)], series: _show(count: null)), isNull);
      expect(next([_ep(1)], series: _show(pending: true)), isNull);
      expect(next([_ep(1)], series: _show(id: -3)), isNull);
    });
  });

  group('cancelling', () {
    test('a running fetch being cancelled says so on the action', () {
      final at = DateTime(2026);
      final running = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        state: FetchRunning(seriesId: 7, episode: 2, startedAt: at),
      );
      expect(running?.verb, ActionVerb.fetching);
      expect(running?.cancelling, isFalse);
      final stopping = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        state: FetchRunning(
          seriesId: 7,
          episode: 2,
          startedAt: at,
          cancelling: true,
        ),
      );
      expect(stopping?.verb, ActionVerb.fetching);
      expect(stopping?.cancelling, isTrue);
      expect(stopping, isNot(equals(running)), reason: 'equality sees it');
    });
  });

  group('furthestWatchedOf', () {
    test('the max watched anchor, or null with nothing watched', () {
      expect(furthestWatchedOf(const []), isNull);
      expect(furthestWatchedOf(const [(anchored: 1, watched: false)]), isNull);
      expect(
        furthestWatchedOf(const [
          (anchored: 1, watched: true),
          (anchored: 3, watched: true),
          (anchored: 2, watched: false),
        ]),
        3,
      );
    });
  });

  group('Next and Continue (the episode in hand)', () {
    test('furthest watched + 1 present and unstarted -> Next', () {
      final a = _act([_ep(1, watched: true), _ep(2), _ep(3)], furthest: 1);
      expect(a?.verb, ActionVerb.next);
      expect(a?.episode, 2);
      expect(a?.target?.anchoredNumber, 2);
    });

    test('furthest watched + 1 present with a resume position -> Continue', () {
      final a = _act([
        _ep(1, watched: true),
        _ep(2, resume: const Duration(minutes: 5)),
      ], furthest: 1);
      expect(a?.verb, ActionVerb.resume);
      expect(a?.episode, 2);
    });

    test(
      'furthest watched comes from WATCH ROWS: a deleted file still counts',
      () {
        // Episodes 1–3 watched and deleted; 4 is the only file. The watch rows
        // say furthest = 3, so next is 4 even though nothing watched is present.
        final a = _act([_ep(4)], furthest: 3);
        expect(a?.verb, ActionVerb.next);
        expect(a?.episode, 4);
      },
    );

    test('a resume point at the credits is not Continue', () {
      const d = Duration(minutes: 24);
      final atCredits = d - const Duration(milliseconds: 33);
      // Nothing watched; episode 1 played out but left unwatched (a hand-set
      // "unwatched" used to hold the auto mark off): no action — not Continue
      // into the last second.
      expect(_act([_ep(1, resume: atCredits, duration: d)]), isNull);
      // Furthest watched 1; episode 2 left at the credits: Next, not Continue.
      final a = _act([
        _ep(1, watched: true),
        _ep(2, resume: atCredits, duration: d),
      ], furthest: 1);
      expect(a?.verb, ActionVerb.next);
      expect(a?.episode, 2);
    });

    test('nothing watched but a part-watched episode -> Continue it', () {
      // Today's rule said "nothing watched = no next"; a viewer mid-way
      // through episode 1 is not unstarted.
      final a = _act([_ep(1, resume: const Duration(minutes: 3)), _ep(2)]);
      expect(a?.verb, ActionVerb.resume);
      expect(a?.episode, 1);
    });

    test('several part-watched, nothing marked watched -> the lowest', () {
      final a = _act([
        _ep(2, resume: const Duration(minutes: 3)),
        _ep(1, resume: const Duration(minutes: 1)),
      ]);
      expect(a?.episode, 1);
    });

    test('nothing watched, nothing in progress -> nothing', () {
      expect(_act([_ep(1), _ep(2)]), isNull);
    });

    test('resolves from the FURTHEST watched, not the first gap', () {
      final eps = [
        _ep(1, watched: true),
        _ep(2),
        _ep(3, watched: true),
        _ep(4),
      ];
      expect(_act(eps, furthest: 3)?.episode, 4);
    });

    test('a present episode at a HIDDEN position still plays as Next', () {
      // You cannot hide an episode you have; a file that appears later for a
      // hidden position is simply next — same as the card behaved before.
      final a = _act([_ep(1, watched: true), _ep(2)], furthest: 1, hidden: {2});
      expect(a?.verb, ActionVerb.next);
    });

    test('the label number is the DISPLAY number of the episode in hand', () {
      final a = _act([_ep(1, watched: true), _ep(2, display: 14)], furthest: 1);
      expect(a?.target?.number, 14);
      expect(a?.episode, 2);
    });
  });

  group('the episode after the furthest watched is absent', () {
    test('a missing slot with no Fetch configured -> nothing (commit 1)', () {
      // Count 12, owns 1–2 both watched: episode 3 is a gap. Without a fetch
      // script there is nothing to offer — the old "caught up" reading.
      expect(
        _act([_ep(1, watched: true), _ep(2, watched: true)], furthest: 2),
        isNull,
      );
    });

    test('a missing slot with Fetch ready -> Fetch', () {
      final a = _act(
        [_ep(1, watched: true), _ep(2, watched: true)],
        furthest: 2,
        fetchReady: true,
      );
      expect(a?.verb, ActionVerb.fetch);
      expect(a?.episode, 3);
      expect(a?.target, isNull);
    });

    test('a HIDDEN missing position -> nothing, even with Fetch ready', () {
      final a = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        hidden: {2},
        fetchReady: true,
      );
      expect(a, isNull);
    });

    test('past the episode count -> nothing (the show is complete)', () {
      final eps = [for (var i = 1; i <= 12; i++) _ep(i, watched: true)];
      expect(_act(eps, furthest: 12, fetchReady: true), isNull);
    });

    test('count unknown: never invent past the highest owned episode', () {
      final a = _act(
        [_ep(1, watched: true), _ep(2, watched: true)],
        furthest: 2,
        series: _show(count: null),
        fetchReady: true,
      );
      expect(a, isNull);
    });

    test('count unknown: an INTERIOR gap is still fetchable', () {
      final a = _act(
        [_ep(1, watched: true), _ep(3)],
        furthest: 1,
        series: _show(count: null),
        fetchReady: true,
      );
      expect(a?.verb, ActionVerb.fetch);
      expect(a?.episode, 2);
    });

    test(
      'NO airing gate: an episode the sources call unaired is fetchable',
      () {
        // Airing show, count known, nothing says episode 3 has aired. The rule
        // passes airedThrough: null by decision — sources can be wrong.
        final a = _act(
          [_ep(1, watched: true), _ep(2, watched: true)],
          furthest: 2,
          series: Series(
            seriesId: 7,
            titles: const Titles(romaji: 'Airing'),
            episodeCount: 12,
            nextAiringEpisode: 3,
            nextAiringAt: DateTime(2099),
          ),
          fetchReady: true,
        );
        expect(a?.verb, ActionVerb.fetch);
      },
    );

    test('a pending placeholder show never offers Fetch', () {
      final a = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        series: _show(id: -5, pending: true),
        fetchReady: true,
      );
      expect(a, isNull);
    });

    test(
      'a fetch running for exactly this episode -> Fetching, with progress',
      () {
        final a = _act(
          [_ep(1, watched: true)],
          furthest: 1,
          fetchReady: true,
          state: FetchRunning(
            seriesId: 7,
            episode: 2,
            startedAt: DateTime(2026),
            progress: 40,
          ),
        );
        expect(a?.verb, ActionVerb.fetching);
        expect(a?.progress, 40);
      },
    );

    test('a Test run borrowing this show id is nobody\'s episode', () {
      final a = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        fetchReady: true,
        state: FetchRunning(
          seriesId: 7,
          episode: 2,
          startedAt: DateTime(2026),
          dryRun: true,
        ),
      );
      expect(a?.verb, ActionVerb.fetch, reason: 'no card claims a Test run');
    });

    test('a fetch running for ANOTHER show -> this one still offers Fetch', () {
      final a = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        fetchReady: true,
        state: FetchRunning(seriesId: 9, episode: 2, startedAt: DateTime(2026)),
      );
      expect(a?.verb, ActionVerb.fetch);
    });

    test('files arrived but unscanned -> Scan, never a second Fetch', () {
      final a = _act(
        [_ep(1, watched: true)],
        furthest: 1,
        fetchReady: true,
        arrived: {2},
      );
      expect(a?.verb, ActionVerb.scan);
      expect(a?.episode, 2);
    });
  });
}
