import 'package:equatable/equatable.dart';

import 'fence_rule.dart';

/// Everything Settings › Scripts holds about Fetch, read in one go.
///
/// [isReady] is the gate every Fetch button stands behind: a script chosen
/// AND approved (its pinned hash on record) AND a destination folder. Any of
/// the three missing and the button is absent — actions fail ABSENT.
class FetchSettings extends Equatable {
  const FetchSettings({
    this.scriptPath,
    this.approvedHash,
    this.destination,
    this.allowList = const [],
    this.fenceEnabled = true,
    this.muteNonVideo = false,
    this.searchMode = false,
  });

  /// How a fresh install starts: nothing chosen, fence on.
  static const FetchSettings defaults = FetchSettings();

  /// The script file, or null when none is chosen.
  final String? scriptPath;

  /// The SHA-256 of the script AS APPROVED. A script whose current hash
  /// differs is not ready until the user reviews it again.
  final String? approvedHash;

  /// The library folder fetched files land in — its path is its identity.
  final String? destination;

  /// The folders the fence lets the script see.
  final List<FenceRule> allowList;

  /// Whether to run inside the fence where the platform has one.
  final bool fenceEnabled;

  /// Hide the loud "not a video" flag in the report.
  final bool muteNonVideo;

  /// The script AS APPROVED declared `# anilocal: mode search`. Recorded
  /// with the hash, so it is exactly as trustworthy as the pin.
  final bool searchMode;

  bool get isReady =>
      scriptPath != null && approvedHash != null && destination != null;

  /// The gate the header's Script tab stands behind.
  bool get isSearchReady => isReady && searchMode;

  FetchSettings copyWith({
    String? Function()? scriptPath,
    String? Function()? approvedHash,
    String? Function()? destination,
    List<FenceRule>? allowList,
    bool? fenceEnabled,
    bool? muteNonVideo,
    bool? searchMode,
  }) => FetchSettings(
    scriptPath: scriptPath == null ? this.scriptPath : scriptPath(),
    approvedHash: approvedHash == null ? this.approvedHash : approvedHash(),
    destination: destination == null ? this.destination : destination(),
    allowList: allowList ?? this.allowList,
    fenceEnabled: fenceEnabled ?? this.fenceEnabled,
    muteNonVideo: muteNonVideo ?? this.muteNonVideo,
    searchMode: searchMode ?? this.searchMode,
  );

  @override
  List<Object?> get props => [
    scriptPath,
    approvedHash,
    destination,
    allowList,
    fenceEnabled,
    muteNonVideo,
    searchMode,
  ];
}
