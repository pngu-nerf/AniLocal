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
class FetchRequest extends Equatable {
  const FetchRequest({
    required this.series,
    required this.episode,
    required this.destination,
    required this.scriptPath,
    required this.scriptHome,
    this.showDirectory,
    this.filesPresent = const [],
    this.dryRun = false,
    this.fenceRules = const [],
    this.fenceEnabled = true,
  });

  /// The approved script to run.
  final String scriptPath;

  /// The folders the fence lets the script see (Settings › Scripts). Empty
  /// with [fenceEnabled] false means the script runs unrestricted.
  final List<FenceRule> fenceRules;
  final bool fenceEnabled;

  final Series series;

  /// The anchored (AniList-faithful) episode position wanted.
  final int episode;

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
  ];
}
