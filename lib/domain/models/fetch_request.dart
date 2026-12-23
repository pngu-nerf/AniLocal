import 'package:equatable/equatable.dart';

import 'fence_rule.dart';
import 'series.dart';

/// The version of the facts contract a script is written against
/// (`docs/fetch-script.md`). Bumped only when a field's meaning changes;
/// additions do not bump it.
const int kFetchApiVersion = 1;

/// Everything the app tells a Fetch script about ONE episode of ONE show. The
/// app passes facts and runs the user's own program; it never knows where the
/// episode comes from. This is the whole of what it says.
///
/// [FetchRequest.search] is the other shape: NO show and NO episode — the
/// script is run in a terminal to find something itself, and only a script
/// whose header declares the mode is ever asked.
class FetchRequest extends Equatable {
  const FetchRequest({
    required Series this.series,
    required int this.episode,
    required this.destination,
    required this.scriptPath,
    required this.scriptHome,
    this.showDirectory,
    this.filesPresent = const [],
    this.dryRun = false,
    this.fenceRules = const [],
    this.fenceEnabled = true,
    this.terminal = false,
  });

  const FetchRequest.search({
    required this.destination,
    required this.scriptPath,
    required this.scriptHome,
    this.fenceRules = const [],
    this.fenceEnabled = true,
  }) : series = null,
       episode = null,
       showDirectory = null,
       filesPresent = const [],
       dryRun = false,
       terminal = true;

  /// True for a search-mode run: no show, no episode, a terminal.
  bool get isSearch => series == null;

  /// Run in a terminal window the user can type into, rather than silently
  /// with pipes: always for a search, and for an episode run when the
  /// script's header asked (`# anilocal: terminal`).
  final bool terminal;

  /// Where a script run in a terminal may leave its closing words for the
  /// report — its output is the terminal's, so this file is the only way
  /// back. Null for a silent run, whose stdout the app already reads.
  String? get reportFile => terminal ? '$scriptHome/terminal-report.txt' : null;

  /// The approved script to run.
  final String scriptPath;

  /// The folders the fence lets the script see (Settings › Scripts). Empty
  /// with [fenceEnabled] false means the script runs unrestricted.
  final List<FenceRule> fenceRules;
  final bool fenceEnabled;

  /// The show wanted; null in search mode.
  final Series? series;

  /// The anchored (AniList-faithful) episode position wanted; null in
  /// search mode.
  final int? episode;

  /// The library folder the user chose for fetched files (its path IS its
  /// identity in this codebase).
  final String destination;

  /// The show's existing folder inside [destination], when the show already
  /// has files there — so a script can drop the episode beside them. Null
  /// when it has none.
  final String? showDirectory;

  /// Paths of the show's files already in the library, so a script can skip
  /// what is there.
  final List<String> filesPresent;

  /// The folder the app gives the script for its own logs and state
  /// (`<data folder>/scripts/<hash>/`), also its HOME and TMPDIR.
  final String scriptHome;

  /// A Test run from Settings: the script is told not to fetch anything.
  final bool dryRun;

  @override
  List<Object?> get props => [
    series,
    episode,
    destination,
    scriptPath,
    scriptHome,
    showDirectory,
    filesPresent,
    dryRun,
    fenceRules,
    fenceEnabled,
    terminal,
  ];
}
