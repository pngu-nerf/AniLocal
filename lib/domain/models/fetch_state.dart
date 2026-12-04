import 'package:equatable/equatable.dart';

import 'metadata_failure.dart';
import 'user_facing_failure.dart';

/// What the Fetch runner is doing right now. Plain Dart (no Flutter): the UI
/// wraps it in a `ValueNotifier`, the domain rule in `watch_order.dart` reads
/// it to decide which verb a card shows.
sealed class FetchState extends Equatable {
  const FetchState();
}

/// Nothing is being fetched.
class FetchIdle extends FetchState {
  const FetchIdle();

  @override
  List<Object?> get props => const [];
}

/// A script is running for ONE episode of ONE show. [progress] and [status]
/// are whatever the script reported through the protocol lines (null until it
/// does); they are information, never a promise.
class FetchRunning extends FetchState {
  const FetchRunning({
    required this.seriesId,
    required this.episode,
    required this.startedAt,
    this.progress,
    this.status,
    this.dryRun = false,
    this.cancelling = false,
  });

  final int seriesId;

  /// The anchored episode position being fetched.
  final int episode;
  final DateTime startedAt;

  /// 0–100 when the script reported it.
  final int? progress;
  final String? status;

  /// A Test run from Settings: the script was told not to fetch anything.
  final bool dryRun;

  /// Cancel was pressed: the script has been told to stop and the runner is
  /// waiting for it to die, draining its output and listing the destination
  /// — up to a second or two, during which every surface says "Cancelling"
  /// and the button that asked is spent.
  final bool cancelling;

  bool isFor(int seriesId, int episode) =>
      this.seriesId == seriesId && this.episode == episode;

  FetchRunning copyWith({int? progress, String? status, bool? cancelling}) =>
      FetchRunning(
        seriesId: seriesId,
        episode: episode,
        startedAt: startedAt,
        progress: progress ?? this.progress,
        status: status ?? this.status,
        dryRun: dryRun,
        cancelling: cancelling ?? this.cancelling,
      );

  @override
  List<Object?> get props => [
    seriesId,
    episode,
    startedAt,
    progress,
    status,
    dryRun,
    cancelling,
  ];
}

/// The script is running in SEARCH mode: in a terminal window, for no
/// particular show. There is no progress and no status — its output is in
/// the terminal, not the app — so this state says only that it is running
/// and whether Cancel was pressed.
class FetchSearching extends FetchState {
  const FetchSearching({required this.startedAt, this.cancelling = false});

  final DateTime startedAt;

  /// See [FetchRunning.cancelling].
  final bool cancelling;

  FetchSearching copyWith({bool? cancelling}) => FetchSearching(
    startedAt: startedAt,
    cancelling: cancelling ?? this.cancelling,
  );

  @override
  List<Object?> get props => [startedAt, cancelling];
}

/// A fetch was asked for while a scan or refresh runs. One library operation
/// at a time, by decision: the scan's rescan and the fetch's arrival diff
/// would otherwise race over the same folder.
class FetchBlockedByScan implements Exception, UserFacingFailure {
  const FetchBlockedByScan();

  @override
  MetadataFailure? get failure => null;

  @override
  String get userMessage =>
      'A scan is running — wait for it to finish before fetching.';
}

/// A fetch was asked for while another fetch runs. One script at a time: the
/// "fetching" verb marks only the running episode, every other card still
/// offers Fetch, so the control must refuse the second.
class FetchAlreadyRunning implements Exception, UserFacingFailure {
  const FetchAlreadyRunning();

  @override
  MetadataFailure? get failure => null;

  @override
  String get userMessage =>
      'A fetch is already running — wait for it to finish.';
}
