import '../../domain/models/fetch_request.dart';

/// The facts a Fetch script receives, as the JSON document written to
/// `facts.json` in the script's home and passed as its first argument. This
/// is the WHOLE contract (`docs/fetch-script.md`): titles in every form the
/// app holds, every provider id, the episode wanted, where to put it, what is
/// already there. Nothing names a source.
Map<String, Object?> fetchFactsJson(FetchRequest r) {
  final ids = r.series.externalIds;
  final t = r.series.titles;
  return {
    'api': kFetchApiVersion,
    'dryRun': r.dryRun,
    'episode': r.episode,
    'show': {
      'titles': {'romaji': t.romaji, 'english': t.english, 'native': t.native},
      'ids': {
        'anilist': ids.anilist,
        'mal': ids.mal,
        'kitsu': ids.kitsu,
        'anidb': ids.anidb,
      },
      'format': r.series.format,
      'episodeCount': r.series.episodeCount,
    },
    'destination': r.destination,
    'showDirectory': r.showDirectory,
    'filesPresent': r.filesPresent,
    'scriptHome': r.scriptHome,
  };
}

/// True when every code unit is 7-bit ASCII.
bool isAscii(String s) => s.codeUnits.every((c) => c < 0x80);

/// The environment variables mirrored from the facts. US-ASCII ONLY: the
/// Dart SDK documents that non-ASCII environment values are "likely" to
/// error, so every string that can carry other scripts — titles, paths — is
/// in the JSON only. `HOME` and `TMPDIR` point at the script's home when that
/// path is ASCII; otherwise they are left as the app's and the JSON carries
/// the path.
Map<String, String> fetchEnvironment(FetchRequest r) {
  final ids = r.series.externalIds;
  final env = <String, String>{
    'ANILOCAL_FETCH_API': '$kFetchApiVersion',
    'ANILOCAL_EPISODE': '${r.episode}',
    'ANILOCAL_DRY_RUN': r.dryRun ? '1' : '0',
    if (ids.anilist != null) 'ANILOCAL_ID_ANILIST': '${ids.anilist}',
    if (ids.mal != null) 'ANILOCAL_ID_MAL': '${ids.mal}',
    if (ids.kitsu != null) 'ANILOCAL_ID_KITSU': '${ids.kitsu}',
    if (ids.anidb != null) 'ANILOCAL_ID_ANIDB': '${ids.anidb}',
    if (r.series.episodeCount != null)
      'ANILOCAL_EPISODE_COUNT': '${r.series.episodeCount}',
  };
  if (isAscii(r.scriptHome)) {
    env['HOME'] = r.scriptHome;
    env['TMPDIR'] = r.scriptHome;
  }
  return env;
}
