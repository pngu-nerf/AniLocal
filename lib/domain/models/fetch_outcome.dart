import 'package:equatable/equatable.dart';

/// A file that appeared in the destination during a fetch run — the before/
/// after diff of the folder, not anything the script claimed.
class ArrivedFile extends Equatable {
  const ArrivedFile({
    required this.path,
    required this.size,
    required this.isVideo,
  });

  final String path;
  final int size;

  /// Decided by extension (video or subtitle sidecar = true). A false here
  /// is what the report flags loudly.
  final bool isVideo;

  @override
  List<Object?> get props => [path, size, isVideo];
}

/// What one script run amounted to. Everything the UI shows about a run is
/// here; nothing the script printed is anywhere else (never the log).
class FetchOutcome extends Equatable {
  const FetchOutcome({
    required this.startedAt,
    required this.duration,
    this.exitCode,
    this.cancelled = false,
    this.failure,
    this.stdoutTail = const [],
    this.stderrTail = const [],
    this.tailsPartial = false,
    this.arrived = const [],
    this.modified = const [],
    this.claimedFiles = const [],
  });

  final DateTime startedAt;
  final Duration duration;

  /// The process exit code; null when the script never started ([failure]
  /// says why). A signal death is NEGATIVE (Dart's convention).
  final int? exitCode;

  /// The user (or quit) stopped it.
  final bool cancelled;

  /// Why the app could not run the script at all — "script is not
  /// executable", "fence profile rejected" — in the app's own words. NEVER
  /// contains the script's output or path: this string reaches the log.
  final String? failure;

  /// The last lines the script printed (bounded), minus protocol lines.
  final List<String> stdoutTail;
  final List<String> stderrTail;

  /// True when the pipes were still open after exit (a grandchild held
  /// them) and the tails were cut off.
  final bool tailsPartial;

  /// New files in the destination since the run began.
  final List<ArrivedFile> arrived;

  /// Pre-existing files whose size or time changed during the run. Listed,
  /// never deletable: a file the script rewrote is not the script's.
  final List<ArrivedFile> modified;

  /// Paths the script reported with `anilocal: file <path>` — information
  /// only; [arrived] is what the app saw.
  final List<String> claimedFiles;

  bool get succeeded => failure == null && !cancelled && exitCode == 0;

  @override
  List<Object?> get props => [
    startedAt,
    duration,
    exitCode,
    cancelled,
    failure,
    stdoutTail,
    stderrTail,
    tailsPartial,
    arrived,
    modified,
    claimedFiles,
  ];
}
