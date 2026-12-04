import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:anilocal/domain/models/fetch_settings.dart';
import 'package:anilocal/domain/models/skip_mode.dart';
import 'package:anilocal/domain/models/source_preference.dart';
import 'package:anilocal/domain/repositories/settings_repository.dart';

/// Shared test double for [SettingsRepository] — returns the production defaults
/// and no-ops on writes. ONE fake in ONE place, so adding a setting updates a
/// single test double (not the old ~20 threaded stub functions in every test).
class FakeSettings implements SettingsRepository {
  const FakeSettings();

  @override
  Future<bool> loadContinueCollapsed() async => false;
  @override
  Future<void> setContinueCollapsed(bool collapsed) async {}

  @override
  Future<bool> loadAutoPlayNext() async => true;
  @override
  Future<void> setAutoPlayNext(bool enabled) async {}

  // Empty = "built-in order, everything enabled" (see applySourceOrder). A test
  // that needs to observe writes uses RecorderSettings (recorder_settings.dart)
  // — this class stays const and side-effect-free.
  @override
  Future<List<SourcePreference>> loadMetadataSourceOrder() async => const [];
  @override
  Future<void> setMetadataSourceOrder(List<SourcePreference> order) async {}

  // No key by default. A test needing one subclasses and overrides.
  @override
  Future<Duration> loadMinSkipLength() async => Duration.zero;
  @override
  Future<void> setMinSkipLength(Duration value) async {}

  @override
  Future<bool> loadCorroborateSkips() async => false;
  @override
  Future<void> setCorroborateSkips(bool enabled) async {}

  @override
  Future<List<SourcePreference>> loadSkipSourceOrder() async => const [];
  @override
  Future<void> setSkipSourceOrder(List<SourcePreference> order) async {}

  @override
  Future<String?> loadSourceClientId(String token) async => null;
  @override
  Future<void> setSourceClientId(String token, String? clientId) async {}

  @override
  Future<SkipMode> loadSkipMode() async => SkipMode.button;
  @override
  Future<void> setSkipMode(SkipMode mode) async {}

  @override
  Future<Duration> loadWatchedThreshold() async => const Duration(seconds: 90);
  @override
  Future<void> setWatchedThreshold(Duration value) async {}

  @override
  Future<bool> loadMissingEnabled() async => true;
  @override
  Future<void> setMissingEnabled(bool enabled) async {}
  @override
  Future<bool> loadAiringEnabled() async => true;
  @override
  Future<void> setAiringEnabled(bool enabled) async {}

  @override
  Future<bool> loadHideNextEpisode() async => false;
  @override
  Future<void> setHideNextEpisode(bool hidden) async {}

  @override
  Future<bool> loadShowContinueWatching() async => true;
  @override
  Future<void> setShowContinueWatching(bool show) async {}

  @override
  Future<bool> loadShowSearchBar() async => true;
  @override
  Future<void> setShowSearchBar(bool show) async {}

  @override
  Future<double> loadRailFraction() async => 0.30;
  @override
  Future<void> setRailFraction(double fraction) async {}

  @override
  Future<double> loadPanelWidth() async => 300;
  @override
  Future<void> setPanelWidth(double width) async {}

  @override
  Future<FetchSettings> loadFetchSettings() async => FetchSettings.defaults;
  @override
  Future<void> setFetchScript(
    String? path, {
    String? approvedHash,
    bool searchMode = false,
  }) async {}
  @override
  Future<void> setFetchDestination(String? path) async {}
  @override
  Future<void> setFetchAllowList(List<FenceRule> rules) async {}
  @override
  Future<void> setFetchFenceEnabled(bool enabled) async {}
  @override
  Future<void> setFetchMuteNonVideo(bool mute) async {}

  @override
  Future<void> resetToDefaults() async {}
}
