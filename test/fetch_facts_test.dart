import 'package:anilocal/data/fetch/fetch_facts.dart';
import 'package:anilocal/domain/models/external_ids.dart';
import 'package:anilocal/domain/models/fetch_request.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:flutter_test/flutter_test.dart';

/// The facts a script receives: everything in the JSON, and an environment
/// that is US-ASCII only (the SDK says a non-ASCII value is "likely" to
/// error — a Japanese title or a `Café` folder must never reach it).
void main() {
  const series = Series(
    seriesId: 7,
    titles: Titles(
      romaji: 'Kaguya-sama',
      english: 'Kaguya-sama: Love Is War',
      native: 'かぐや様は告らせたい',
    ),
    externalIds: ExternalIds(anilist: 101921, mal: 37999),
    format: 'TV',
    episodeCount: 12,
  );
  const request = FetchRequest(
    series: series,
    episode: 4,
    destination: '/Volumes/Local/anime tempCafé アニメ',
    showDirectory: '/Volumes/Local/anime tempCafé アニメ/Kaguya',
    filesPresent: ['/Volumes/Local/anime tempCafé アニメ/Kaguya/ep1.mkv'],
    scriptPath: '/Users/me/fetch.sh',
    scriptHome: '/Users/me/Library/Application Support/anilocal/scripts/ab12',
  );

  test('the JSON carries every fact, non-ASCII included', () {
    final json = fetchFactsJson(request);
    expect(json['api'], kFetchApiVersion);
    expect(json['mode'], 'episode');
    expect(json.containsKey('reportFile'), isTrue);
    expect(json['reportFile'], isNull, reason: 'stdout is read instead');
    expect(
      fetchEnvironment(request).containsKey('ANILOCAL_REPORT_FILE'),
      isFalse,
    );
    expect(json['episode'], 4);
    expect(json['dryRun'], isFalse);
    final show = json['show'] as Map;
    expect((show['titles'] as Map)['native'], 'かぐや様は告らせたい');
    expect((show['ids'] as Map)['anilist'], 101921);
    expect((show['ids'] as Map)['kitsu'], isNull);
    expect(show['format'], 'TV');
    expect(show['episodeCount'], 12);
    expect(json['destination'], '/Volumes/Local/anime tempCafé アニメ');
    expect(json['showDirectory'], endsWith('/Kaguya'));
    expect(json['filesPresent'], hasLength(1));
    expect(json['scriptHome'], endsWith('/ab12'));
    expect(
      json.containsKey('fenceRules'),
      isFalse,
      reason: 'app policy, not a fact',
    );
    expect(json.containsKey('scriptPath'), isFalse);
  });

  test('the environment mirrors only ASCII scalars', () {
    final env = fetchEnvironment(request);
    expect(env['ANILOCAL_FETCH_API'], '1');
    expect(env['ANILOCAL_MODE'], 'episode');
    expect(env['ANILOCAL_EPISODE'], '4');
    expect(env['ANILOCAL_ID_ANILIST'], '101921');
    expect(env['ANILOCAL_ID_MAL'], '37999');
    expect(env.containsKey('ANILOCAL_ID_KITSU'), isFalse);
    expect(env['ANILOCAL_EPISODE_COUNT'], '12');
    expect(env['ANILOCAL_DRY_RUN'], '0');
    expect(env['HOME'], request.scriptHome);
    expect(env['TMPDIR'], request.scriptHome);
    for (final v in env.values) {
      expect(isAscii(v), isTrue, reason: v);
    }
    expect(env.values.any((v) => v.contains('Café')), isFalse);
    expect(
      env.values.any((v) => v.contains('Kaguya')),
      isFalse,
      reason: 'titles are JSON-only',
    );
  });

  test('a non-ASCII script home is left out of HOME/TMPDIR', () {
    const r = FetchRequest(
      series: series,
      episode: 1,
      destination: '/d',
      scriptPath: '/s',
      scriptHome: '/Users/José/Library/anilocal/scripts/ab12',
    );
    final env = fetchEnvironment(r);
    expect(env.containsKey('HOME'), isFalse);
    expect(env.containsKey('TMPDIR'), isFalse);
    expect(fetchFactsJson(r)['scriptHome'], contains('José'));
  });

  test('a dry run says so in both places', () {
    const r = FetchRequest(
      series: series,
      episode: 1,
      destination: '/d',
      scriptPath: '/s',
      scriptHome: '/h',
      dryRun: true,
    );
    expect(fetchEnvironment(r)['ANILOCAL_DRY_RUN'], '1');
    expect(fetchFactsJson(r)['dryRun'], isTrue);
  });

  test('search mode: no show and no episode, the same keys', () {
    const search = FetchRequest.search(
      destination: '/Volumes/Local/anime',
      scriptPath: '/Users/me/fetch.sh',
      scriptHome: '/Users/me/scripts/ab12',
    );
    final json = fetchFactsJson(search);
    expect(json['mode'], 'search');
    expect(json.containsKey('show'), isTrue);
    expect(json['show'], isNull);
    expect(json.containsKey('episode'), isTrue);
    expect(json['episode'], isNull);
    expect(json['showDirectory'], isNull);
    expect(json['filesPresent'], isEmpty);
    expect(json['destination'], '/Volumes/Local/anime');
    expect(json['dryRun'], isFalse);

    final env = fetchEnvironment(search);
    expect(env['ANILOCAL_MODE'], 'search');
    expect(env.containsKey('ANILOCAL_EPISODE'), isFalse);
    expect(env.keys.where((k) => k.startsWith('ANILOCAL_ID_')), isEmpty);
    expect(env['HOME'], '/Users/me/scripts/ab12');
    // The way back: a search-mode script's output is the terminal's.
    expect(json['reportFile'], '/Users/me/scripts/ab12/terminal-report.txt');
    expect(env['ANILOCAL_REPORT_FILE'], json['reportFile']);
  });

  test(
    'an episode run in a terminal: the same facts, plus the report file',
    () {
      const inTerminal = FetchRequest(
        series: series,
        episode: 4,
        destination: '/Volumes/Local/anime',
        scriptPath: '/Users/me/fetch.sh',
        scriptHome: '/Users/me/scripts/ab12',
        terminal: true,
      );
      final json = fetchFactsJson(inTerminal);
      expect(json['mode'], 'episode');
      expect(json['episode'], 4);
      expect(json['show'], isNotNull);
      expect(json['reportFile'], '/Users/me/scripts/ab12/terminal-report.txt');
      final env = fetchEnvironment(inTerminal);
      expect(env['ANILOCAL_EPISODE'], '4');
      expect(env['ANILOCAL_REPORT_FILE'], json['reportFile']);
    },
  );
}
