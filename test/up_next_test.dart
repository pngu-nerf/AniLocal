import 'package:anilocal/data/cache/cache_database.dart';
import 'package:anilocal/data/cache/drift_library_repository.dart';
import 'package:anilocal/data/cache/skip_view_source.dart';
import 'package:anilocal/data/skip/skip_provider.dart';
import 'package:anilocal/domain/models/episode.dart';
import 'package:anilocal/domain/models/next_result.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

CachedSeriesRow _series(int id, {int? episodeCount}) => CachedSeriesRow(
  seriesId: id,
  romaji: 'Series $id',
  english: null,
  nativeTitle: null,
  format: 'TV',
  episodeCount: episodeCount,
  coverImageUrl: null,
  coverImagePath: null,
);

CachedFileRow _file(int seriesId, int ep) => CachedFileRow(
  folderPath: '/lib/s$seriesId',
  relativePath: 'ep$ep.mkv',
  fileSize: 1,
  modifiedAtMs: ep,
  seriesId: seriesId,
  episodeNumber: ep,
  parsedTitle: 'Series $seriesId',
  matchScore: 1,
  releaseGroup: null,
  pendingIdentification: false,
);

void main() {
  late CacheDatabase db;
  late DriftLibraryRepository repo;

  Future<void> seed(List<CachedSeriesRow> series, List<CachedFileRow> files) =>
      db.applySync(
        seriesUpserts: series,
        fileUpserts: files,
        removedKeys: const [],
      );

  Future<void> markWatched(int seriesId, int ep) => db.upsertWatchState(
    WatchStateRow(
      seriesId: seriesId,
      episode: ep,
      resumePositionMs: 0,
      durationMs: 0,
      watched: true,
      watchedManual: false,
      updatedAtMs: ep,
    ),
  );

  Future<Episode> ep(int seriesId, int number) async =>
      (await repo.episodesFor(seriesId)).firstWhere((e) => e.number == number);

  setUp(() {
    db = CacheDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(
      db,
      skipView: SkipViewSource.fixed(order: kBuiltInSkipOrder),
    );
  });

  tearDown(() => db.close());

  group('nextEpisode (within-season only)', () {
    test('returns the next anchored episode in the same series', () async {
      await seed(
        [_series(1, episodeCount: 12)],
        [_file(1, 1), _file(1, 2), _file(1, 3)],
      );
      final result = await repo.nextEpisode(await ep(1, 2));
      expect(result, isA<NextEpisode>());
      final next = (result as NextEpisode).episode;
      expect(next.seriesId, 1);
      expect(next.number, 3);
    });

    test(
      'the last in-library episode returns NoNextEpisode (clean boundary)',
      () async {
        // This is the season-boundary answer today AND the seam where
        // cross-season (the AniList SEQUEL relation) will slot in later.
        await seed(
          [_series(1, episodeCount: 12)],
          [_file(1, 1), _file(1, 2), _file(1, 3)],
        );
        expect(await repo.nextEpisode(await ep(1, 3)), isA<NoNextEpisode>());
      },
    );

    test(
      'does not invent an episode you do not have (gap) -> NoNext',
      () async {
        await seed([_series(1, episodeCount: 12)], [_file(1, 1), _file(1, 2)]);
        expect(await repo.nextEpisode(await ep(1, 2)), isA<NoNextEpisode>());
      },
    );
  });

  group('furthestWatched', () {
    test('the furthest watched anchor of a started series', () async {
      await seed(
        [_series(1, episodeCount: 12)],
        [_file(1, 1), _file(1, 2), _file(1, 3)],
      );
      await markWatched(1, 1);
      expect(await repo.furthestWatched(1), 1);
      await markWatched(1, 3);
      expect(await repo.furthestWatched(1), 3);
    });

    test('an unstarted series -> null', () async {
      await seed([_series(1, episodeCount: 12)], [_file(1, 1), _file(1, 2)]);
      expect(await repo.furthestWatched(1), isNull);
    });

    test('a watch row whose FILE is gone still counts', () async {
      // Watched 1 and 2, then deleted both files; only 3 remains. The watch
      // rows outlive the files, so the viewer is still "at 2".
      await seed(
        [_series(1, episodeCount: 12)],
        [_file(1, 1), _file(1, 2), _file(1, 3)],
      );
      await markWatched(1, 1);
      await markWatched(1, 2);
      await seed([_series(1, episodeCount: 12)], [_file(1, 3)]);
      expect(await repo.furthestWatched(1), 2);
      expect((await repo.snapshot()).furthestWatched[1], 2);
    });

    test('the snapshot carries the same fact for every show at once', () async {
      await seed(
        [_series(1, episodeCount: 12), _series(2, episodeCount: 12)],
        [_file(1, 1), _file(1, 2), _file(2, 1)],
      );
      await markWatched(1, 2);
      final snap = await repo.snapshot();
      expect(snap.furthestWatched, {1: 2});
    });
  });
}
