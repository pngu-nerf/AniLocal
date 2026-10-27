import 'package:equatable/equatable.dart';

import 'fetch_outcome.dart';

/// One episode's run inside a report.
class FetchRunResult extends Equatable {
  const FetchRunResult({
    required this.seriesId,
    required this.seriesTitle,
    required this.episode,
    required this.outcome,
  });

  final int seriesId;
  final String seriesTitle;

  /// The anchored episode position that was asked for.
  final int episode;
  final FetchOutcome outcome;

  @override
  List<Object?> get props => [seriesId, seriesTitle, episode, outcome];
}

/// What the end-of-run dialog and Settings › Scripts › Last run show: every
/// run of the fetch (one in slice 1, a bundle later), what arrived, and what
/// the script said. Held in memory for the app's lifetime only.
class FetchReport extends Equatable {
  const FetchReport({required this.runs, required this.finishedAt});

  final List<FetchRunResult> runs;
  final DateTime finishedAt;

  List<ArrivedFile> get arrived => [for (final r in runs) ...r.outcome.arrived];

  List<ArrivedFile> get modified => [
    for (final r in runs) ...r.outcome.modified,
  ];

  /// The files the report flags loudly: arrivals that are neither video nor
  /// subtitle sidecars.
  List<ArrivedFile> get nonVideoArrived => [
    for (final f in arrived)
      if (!f.isVideo) f,
  ];

  bool get anyArrived => arrived.isNotEmpty;
  bool get anyFailed => runs.any((r) => !r.outcome.succeeded);

  @override
  List<Object?> get props => [runs, finishedAt];
}
