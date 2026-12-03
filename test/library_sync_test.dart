import 'dart:convert';
import 'dart:io';

import 'package:anilocal/data/anilist/anilist_client.dart';
import 'package:anilocal/data/aniskip/aniskip_client.dart';
import 'package:anilocal/data/cache/art_cache.dart';
import 'package:anilocal/data/cache/cache_database.dart';
import 'package:anilocal/data/cache/drift_library_repository.dart';
import 'package:anilocal/data/cache/skip_view_source.dart';
import 'package:anilocal/data/metadata/anilist_metadata_provider.dart';
import 'package:anilocal/data/scanner/filename_parser.dart';
import 'package:anilocal/data/scanner/folder_scanner.dart';
import 'package:anilocal/data/scanner/heuristic_filename_parser.dart';
import 'package:anilocal/data/scanner/series_matcher.dart';
import 'package:anilocal/data/skip/aniskip_skip_provider.dart';
import 'package:anilocal/data/skip/skip_provider.dart';
import 'package:anilocal/sync/library_sync.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_art.dart';
import 'support/graphql_request.dart';

http.Response _page(List<Map<String, dynamic>> media) => http.Response(
  jsonEncode({
    'data': {
      'Page': {'media': media},
    },
  }),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _m(int id, String romaji, String cover) => {
  'id': id,
  'title': {'romaji': romaji, 'english': null, 'native': null},
  'format': 'TV',
  'episodes': 26,
  'coverImage': {'extraLarge': cover, 'large': cover, 'medium': cover},
};

void main() {
  group('LibrarySync', () {
    late Directory dir;
    late CacheDatabase db;
    late LibrarySync sync;
    late DriftLibraryRepository repo;
    // The same pipeline over the same cache with another parser — how the
    // "parser learned a word" rescan is exercised.
    late LibrarySync Function(FilenameParser parser) buildSync;
    var anilistCalls = 0;

    Future<File> touch(String name, {String content = 'x'}) async {
      final f = File('${dir.path}/$name');
      await f.writeAsString(content);
      return f;
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('anilocal_sync_');
      anilistCalls = 0;
      db = CacheDatabase(NativeDatabase.memory());
      final artDir = await Directory('${dir.path}/art').create();

      final mock = MockClient((req) async {
        if (req.method == 'POST') {
          anilistCalls++;
          final search = (graphqlVariables(req)['search']) as String;
          if (search.toLowerCase().contains('cowboy')) {
            return _page([_m(1, 'Cowboy Bebop', 'https://art.test/1.jpg')]);
          }
          return _page(const []); // no match
        }
        return http.Response.bytes(kFakeJpeg, 200); // art bytes
      });

      buildSync = (FilenameParser parser) => LibrarySync(
        scanner: const FileSystemFolderScanner(),
        parser: parser,
        matcher: SeriesMatcher(
          providers: [AniListMetadataProvider(AniListClient(httpClient: mock))],
        ),
        cache: db,
        art: ArtCache(httpClient: mock, directory: () async => artDir),
        skipProviders: [
          AniSkipSkipProvider(
            AniSkipClient(
              httpClient: MockClient((_) async => http.Response('', 404)),
            ),
          ),
        ],
      );
      sync = buildSync(const HeuristicFilenameParser());
      repo = DriftLibraryRepository(
        db,
        skipView: SkipViewSource.fixed(order: kBuiltInSkipOrder),
      );
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    test(
      'first scan: matches one series, records the no-match, caches art',
      () async {
        await touch('Cowboy Bebop - 01.mkv');
        await touch('Totally Unknown Show - 01.mkv');

        final s = await sync.sync([dir.path]);

        expect(s.filesScanned, 2);
        expect(s.matched, 1);
        expect(s.unmatched, 1);

        final series = await repo.allSeries();
        expect(series.single.titles.romaji, 'Cowboy Bebop');
        // Art downloaded to a local file that exists.
        expect(series.single.coverImageRef, isNotNull);
        expect(File(series.single.coverImageRef!).existsSync(), isTrue);

        final unmatched = await repo.unmatchedFiles();
        expect(unmatched.single.parsedTitle, 'Totally Unknown Show');
      },
    );

    test(
      'rescan with no changes: nothing reprocessed, no AniList calls',
      () async {
        await touch('Cowboy Bebop - 01.mkv');
        await touch('Totally Unknown Show - 01.mkv');
        await sync.sync([dir.path]);
        final callsAfterFirst = anilistCalls;

        final s = await sync.sync([dir.path]);

        expect(s.unchanged, 2);
        expect(s.processed, 0);
        expect(
          anilistCalls,
          callsAfterFirst,
          reason: 'no refetch of unchanged',
        );
        // The no-match file is still recorded, not vanished.
        expect((await repo.unmatchedFiles()).length, 1);
      },
    );

    test('bare-numbered files join their folder\'s show — including ones an '
        'earlier scan had already matched on the bare number', () async {
      await Directory('${dir.path}/Cowboy Bebop').create();
      await touch('Cowboy Bebop/Cowboy Bebop - 01.mkv');
      await touch('Cowboy Bebop/3.mkv');
      await sync.sync([dir.path]);
      // What the old parser left behind: "3" searched as a title and matched
      // to some other show.
      final wrong = (await db.allFileRows()).firstWhere(
        (f) => f.relativePath == 'Cowboy Bebop/3.mkv',
      );
      expect(wrong.seriesId, 1, reason: 'read from the folder on a first scan');
      await db.upsertFiles([
        CachedFileRow(
          folderPath: wrong.folderPath,
          relativePath: wrong.relativePath,
          fileSize: wrong.fileSize,
          modifiedAtMs: wrong.modifiedAtMs,
          seriesId: 1,
          episodeNumber: null,
          parsedTitle: '3',
          matchScore: 0.67,
          releaseGroup: null,
          pendingIdentification: false,
        ),
      ]);

      // Bytes unchanged, but the path no longer reads as "3": identified again.
      final s = await sync.sync([dir.path]);
      expect(s.processed, 1);
      final healed = (await db.allFileRows()).firstWhere(
        (f) => f.relativePath == 'Cowboy Bebop/3.mkv',
      );
      expect(healed.parsedTitle, 'Cowboy Bebop');
      expect(healed.episodeNumber, 3);
      expect(healed.seriesId, 1);

      // And settled: the next scan leaves it alone.
      expect((await sync.sync([dir.path])).unchanged, 2);
    });

    test('a confirmed-unmatched file is re-identified once the parser reads it '
        'differently, and not before', () async {
      await touch('Cowboy Bebop - 01.mkv');
      // Yesterday's parser left junk in the title: no match, confirmed.
      final stale = buildSync(const _JunkTitleParser());
      await stale.sync([dir.path]);
      expect((await repo.unmatchedFiles()).single.parsedTitle, 'Zzz Junk');
      final callsAfterFirst = anilistCalls;

      // Same parser, same name: still never retried.
      final again = await stale.sync([dir.path]);
      expect(again.unchanged, 1);
      expect(anilistCalls, callsAfterFirst);

      // Today's parser reads the name to a different title: asked again,
      // matched, gone from Unmatched — no fix-match needed.
      final s = await buildSync(
        const HeuristicFilenameParser(),
      ).sync([dir.path]);
      expect(s.processed, 1);
      expect(s.matched, 1);
      expect(anilistCalls, greaterThan(callsAfterFirst));
      expect(await repo.unmatchedFiles(), isEmpty);
      expect((await repo.allSeries()).single.titles.romaji, 'Cowboy Bebop');
    });

    test(
      'adding an episode of a known series: only that file, no AniList call',
      () async {
        await touch('Cowboy Bebop - 01.mkv');
        await sync.sync([dir.path]);
        final callsAfterFirst = anilistCalls;

        await touch('Cowboy Bebop - 02.mkv');
        final s = await sync.sync([dir.path]);

        expect(s.processed, 1);
        expect(s.unchanged, 1);
        expect(s.totalLookups, 0, reason: 'known series reused from cache');
        expect(
          s.lookupsBySource,
          isEmpty,
          reason: 'nothing was asked, so no source is named',
        );
        expect(anilistCalls, callsAfterFirst);
        final episodes = await repo.episodesFor(1);
        expect(episodes.map((e) => e.number), [1, 2]);
      },
    );

    test('removing a file: cache updates, orphan series pruned', () async {
      final ep1 = await touch('Cowboy Bebop - 01.mkv');
      await sync.sync([dir.path]);
      expect((await repo.allSeries()).length, 1);
      await db.upsertSkipAnswer(
        const SkipSourceAnswerRow(
          seriesId: 1,
          episode: 1,
          source: 'chapters',
          introStartMs: 0,
          introEndMs: 90000,
          askedAtMs: 0,
        ),
      );

      await ep1.delete();
      final s = await sync.sync([dir.path]);

      expect(s.removed, 1);
      expect(
        await repo.allSeries(),
        isEmpty,
      ); // last episode gone -> series pruned
      expect(await repo.episodesFor(1), isEmpty);
      // ONE prune policy: what is derived from the files goes with them; what
      // is the show's memory stays, so a show that comes back keeps its id.
      expect(await db.allSkipAnswers(), isEmpty, reason: 'derived — pruned');
      expect(
        (await db.externalIdsBySeriesId())[1]?.anilist,
        1,
        reason: 'identity memory — kept',
      );
    });

    test('a file that vanishes between listing and stat is not cached', () async {
      // `File.stat()` on a vanished file does not throw; it reports notFound
      // with size -1 and a 1970 date. Cached, that would be a bogus fingerprint
      // that looks changed on every later scan.
      await touch('Cowboy Bebop - 01.mkv');
      final ghost = '${dir.path}/Cowboy Bebop - 02.mkv';
      final ghostSync = LibrarySync(
        scanner: _GhostScanner(const FileSystemFolderScanner(), extra: ghost),
        parser: const HeuristicFilenameParser(),
        matcher: sync.matcher,
        cache: db,
        art: sync.art,
        skipProviders: const [],
      );
      final s = await ghostSync.sync([dir.path]);
      expect(s.filesScanned, 1, reason: 'the ghost was listed but not counted');
      expect((await db.allFileRows()).map((f) => f.relativePath), [
        'Cowboy Bebop - 01.mkv',
      ]);
    });

    test(
      'transient AniList error: file kept as a pending placeholder, retried',
      () async {
        // A matcher whose search always throws (e.g. 429).
        final failing = LibrarySync(
          scanner: const FileSystemFolderScanner(),
          parser: const HeuristicFilenameParser(),
          matcher: SeriesMatcher(
            providers: [
              AniListMetadataProvider(
                AniListClient(
                  httpClient: MockClient(
                    (_) async => http.Response('boom', 500),
                  ),
                ),
              ),
            ],
          ),
          cache: db,
          art: ArtCache(
            httpClient: MockClient(
              (_) async => http.Response.bytes(kFakeJpeg, 200),
            ),
            directory: () async => dir,
          ),
          skipProviders: [
            AniSkipSkipProvider(
              AniSkipClient(
                httpClient: MockClient((_) async => http.Response('', 404)),
              ),
            ),
          ],
        );
        await touch('Cowboy Bebop - 01.mkv');

        final s = await failing.sync([dir.path]);

        expect(s.errored, 1);
        expect(s.matched, 0);
        expect(s.unmatched, 0);
        // NOT confused with confirmed-unmatched (it's "not yet tried").
        expect(await repo.unmatchedFiles(), isEmpty);
        // Kept and shown as a NAMED placeholder (immediate population), not dropped.
        final placeholder = (await repo.allSeries()).single;
        expect(placeholder.pending, isTrue);
        expect(placeholder.titles.romaji, 'Cowboy Bebop');
        expect(placeholder.coverImageRef, isNull);

        // A later healthy scan (the shared `sync`, AniList up) upgrades it IN
        // PLACE to the real match — no user action, no re-add.
        final s2 = await sync.sync([dir.path]);
        expect(s2.matched, 1, reason: 'pending file re-identified once online');
        final matched = (await repo.allSeries()).single;
        expect(matched.pending, isFalse);
        expect(matched.seriesId, 1);
        expect(matched.titles.romaji, 'Cowboy Bebop');
        expect(await repo.unmatchedFiles(), isEmpty);
      },
    );

    test(
      'unreadable watched folder: cached files preserved, surfaced loudly',
      () async {
        // Scan a subfolder, then make it unreadable (delete it) and rescan it.
        final libDir = await Directory('${dir.path}/lib').create();
        await File('${libDir.path}/Cowboy Bebop - 01.mkv').writeAsString('x');
        await sync.sync([libDir.path]);
        expect((await repo.allSeries()).length, 1);

        await libDir.delete(recursive: true); // folder vanished -> unreadable
        final s = await sync.sync([libDir.path]);

        expect(s.unreadableFolders, [libDir.path]);
        expect(
          s.removed,
          0,
          reason: 'do NOT delete files under an unreadable folder',
        );
        expect(
          (await repo.allSeries()).length,
          1,
          reason: 'cached items preserved',
        );
      },
    );
  });
}

/// A scanner that lists one path that does not exist, standing in for a file
/// deleted or moved in the instant between the directory walk and its stat.
class _GhostScanner extends FolderScanner {
  const _GhostScanner(this.inner, {required this.extra});

  final FolderScanner inner;
  final String extra;

  @override
  Future<List<String>> findVideoFiles(String folderPath) async => [
    ...await inner.findVideoFiles(folderPath),
    extra,
  ];
}

/// A parser that reads every name to the same junk title the mock never
/// answers — stands in for "the noise list did not know a word yet".
class _JunkTitleParser implements FilenameParser {
  const _JunkTitleParser();

  @override
  ParsedFilename parse(String path) =>
      ParsedFilename(rawName: path, title: 'Zzz Junk', episodeNumber: 1);
}
