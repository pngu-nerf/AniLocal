import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:anilocal/domain/models/fetch_settings.dart';
import 'package:anilocal/domain/models/skip_mode.dart';
import 'package:anilocal/domain/models/source_preference.dart';

import 'fake_settings.dart';

/// [FakeSettings] that RECORDS what reached the repository, so a test can
/// assert on the write and only the write. Reads still come from the
/// production defaults, except the two a panel reads back after writing —
/// the metadata source order and per-source client IDs — which round-trip
/// through [metadataOrder] / [clientIds] so the UI derives from the STORED
/// value, not a snapshot.
///
/// Every write also lands in [writes] as a `key=value` line, in order.
class RecorderSettings extends FakeSettings {
  RecorderSettings({
    this.metadataOrder = const [],
    this.clientIds = const {},
    this.fetch = FetchSettings.defaults,
  });

  /// The Fetch settings — round-tripped, because the Scripts panel derives
  /// its rows from the STORED value after every write.
  FetchSettings fetch;

  @override
  Future<FetchSettings> loadFetchSettings() async => fetch;
  @override
  Future<void> setFetchScript(
    String? path, {
    String? approvedHash,
    bool searchMode = false,
  }) async {
    fetch = fetch.copyWith(
      scriptPath: () => path,
      approvedHash: () => approvedHash,
      searchMode: approvedHash != null && searchMode,
    );
    writes.add('fetchScript=$path:${approvedHash ?? ''}');
  }

  @override
  Future<void> setFetchDestination(String? path) async {
    fetch = fetch.copyWith(destination: () => path);
    writes.add('fetchDestination=$path');
  }

  @override
  Future<void> setFetchAllowList(List<FenceRule> rules) async {
    fetch = fetch.copyWith(allowList: rules);
    writes.add('fetchAllow=${encodeFenceRules(rules).replaceAll('\n', ';')}');
  }

  @override
  Future<void> setFetchFenceEnabled(bool enabled) async {
    fetch = fetch.copyWith(fenceEnabled: enabled);
    writes.add('fetchFence=$enabled');
  }

  @override
  Future<void> setFetchMuteNonVideo(bool mute) async {
    fetch = fetch.copyWith(muteNonVideo: mute);
    writes.add('fetchMute=$mute');
  }

  /// Every write, in order, as `key=value`.
  final List<String> writes = [];

  /// The persisted metadata source order — what `setMetadataSourceOrder` wrote.
  List<SourcePreference> metadataOrder;

  /// Per-source client IDs — what `setSourceClientId` wrote.
  Map<String, String?> clientIds;

  @override
  Future<void> setAutoPlayNext(bool enabled) async =>
      writes.add('autoPlayNext=$enabled');
  @override
  Future<void> setSkipMode(SkipMode mode) async =>
      writes.add('skip=${mode.name}');
  @override
  Future<void> setMissingEnabled(bool enabled) async =>
      writes.add('missing=$enabled');
  @override
  Future<void> setHideNextEpisode(bool hidden) async =>
      writes.add('hideNext=$hidden');
  @override
  Future<void> setShowContinueWatching(bool show) async =>
      writes.add('continue=$show');
  @override
  Future<void> setShowSearchBar(bool show) async => writes.add('search=$show');
  @override
  Future<void> setWatchedThreshold(Duration v) async =>
      writes.add('threshold=${v.inSeconds}');
  @override
  Future<void> setMinSkipLength(Duration v) async =>
      writes.add('minSkip=${v.inSeconds}');
  @override
  Future<void> resetToDefaults() async => writes.add('reset');

  @override
  Future<List<SourcePreference>> loadMetadataSourceOrder() async =>
      metadataOrder;
  @override
  Future<void> setMetadataSourceOrder(List<SourcePreference> order) async {
    metadataOrder = order;
    writes.add(
      'metadataOrder=${[for (final p in order) '${p.token}:${p.enabled}'].join(',')}',
    );
  }

  @override
  Future<String?> loadSourceClientId(String token) async => clientIds[token];
  @override
  Future<void> setSourceClientId(String token, String? clientId) async {
    clientIds = {...clientIds, token: clientId};
    writes.add('clientId[$token]=$clientId');
  }
}
