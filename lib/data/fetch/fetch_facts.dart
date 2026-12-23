import '../../domain/models/fetch_request.dart';

/// The `mode` a script is run in: one episode of one show, or a search the
/// script conducts itself in a terminal.
const String kFetchModeEpisode = 'episode';
const String kFetchModeSearch = 'search';

/// The facts a Fetch script receives, as the JSON document written to
/// `facts.json` in the script's home and passed as its first argument. This
/// is the WHOLE contract (`docs/fetch-script.md`): titles in every form the
/// app holds, every provider id, the episode wanted, where to put it, what is
/// already there. Nothing names a source.
///
/// In search mode `show` and `episode` are null — the keys stay, so a script
/// reads one shape — and only a script that declared the mode is sent them.
Map<String, Object?> fetchFactsJson(FetchRequest r) {
  final series = r.series;
  return {
    'api': kFetchApiVersion,
    'mode': r.isSearch ? kFetchModeSearch : kFetchModeEpisode,
    'dryRun': r.dryRun,
    'episode': r.episode,
    'show': series == null
        ? null
        : {
            'titles': {
              'romaji': series.titles.romaji,
              'english': series.titles.english,
              'native': series.titles.native,
            },
            'ids': {
              'anilist': series.externalIds.anilist,
              'mal': series.externalIds.mal,
              'kitsu': series.externalIds.kitsu,
              'anidb': series.externalIds.anidb,
            },
            'format': series.format,
            'episodeCount': series.episodeCount,
          },
    'destination': r.destination,
    'showDirectory': r.showDirectory,
    'filesPresent': r.filesPresent,
    'scriptHome': r.scriptHome,
    'reportFile': r.reportFile,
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
  final ids = r.series?.externalIds;
  final env = <String, String>{
    'ANILOCAL_FETCH_API': '$kFetchApiVersion',
    'ANILOCAL_MODE': r.isSearch ? kFetchModeSearch : kFetchModeEpisode,
    if (r.episode != null) 'ANILOCAL_EPISODE': '${r.episode}',
    'ANILOCAL_DRY_RUN': r.dryRun ? '1' : '0',
    if (ids?.anilist != null) 'ANILOCAL_ID_ANILIST': '${ids!.anilist}',
    if (ids?.mal != null) 'ANILOCAL_ID_MAL': '${ids!.mal}',
    if (ids?.kitsu != null) 'ANILOCAL_ID_KITSU': '${ids!.kitsu}',
    if (ids?.anidb != null) 'ANILOCAL_ID_ANIDB': '${ids!.anidb}',
    if (r.series?.episodeCount != null)
      'ANILOCAL_EPISODE_COUNT': '${r.series!.episodeCount}',
  };
  if (isAscii(r.scriptHome)) {
    env['HOME'] = r.scriptHome;
    env['TMPDIR'] = r.scriptHome;
    final report = r.reportFile;
    if (report != null) env['ANILOCAL_REPORT_FILE'] = report;
  }
  return env;
}
