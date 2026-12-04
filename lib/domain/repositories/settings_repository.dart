import '../models/fence_rule.dart';
import '../models/fetch_settings.dart';
import '../models/skip_mode.dart';
import '../models/source_preference.dart';

/// Default watched-threshold on first run — ~a typical ED/credits length, so the
/// old proportional-90% behavior is roughly preserved. Lives here (domain) so
/// both the data impl and the UI can read it without a cross-layer import.
const watchedThresholdDefault = Duration(seconds: 90);

/// The largest watched-threshold the min:sec input accepts (9:59).
const watchedThresholdMax = Duration(minutes: 9, seconds: 59);

/// The most a user may set the minimum-skip floor to. Ten minutes is already
/// longer than any theme; the cap exists so a hand-edited store cannot hide
/// every skip in the library.
const minSkipLengthMax = Duration(seconds: 600);

/// Bounds for the two persisted layout sizes. Defined HERE, next to the
/// settings they bound, because the repository clamps on load (a hand-edited
/// store must always yield a usable value) and the screens clamp on drag —
/// and two homes for one bound is how they drift.
const double panelWidthDefault = 300;
const double panelWidthMin = 220;
const double panelWidthMax = 480;
const double railFractionDefault = 0.30;
const double railFractionMin = 0.18;
const double railFractionMax = 0.45;

/// THE single source for app-wide preferences — one injected object that owns
/// every setting's load + persist, instead of threading ~20 individual
/// `load*/set*` functions through the widget tree (CLAUDE.md: "cross-cutting
/// config injected as one object, not threaded"). Adding a setting = one method
/// here + its impl + the reader; no re-plumbing.
///
/// Backed by the local key/value store; every getter has a sensible default so a
/// first run (or a hand-edited store) is always valid.
abstract interface class SettingsRepository {
  /// "Continue watching" section collapsed (homepage). Default false (expanded).
  Future<bool> loadContinueCollapsed();
  Future<void> setContinueCollapsed(bool collapsed);

  /// Auto-play the next episode at end. Default true.
  Future<bool> loadAutoPlayNext();
  Future<void> setAutoPlayNext(bool enabled);

  /// User's metadata-source order and on/off flags, top first. Empty on a
  /// first run, which [applySourceOrder] reads as "use the built-in order with
  /// everything enabled" — so a fresh install needs no seeding.
  Future<List<SourcePreference>> loadMetadataSourceOrder();
  Future<void> setMetadataSourceOrder(List<SourcePreference> order);

  /// The client ID the user supplied for [token], or null when they haven't.
  ///
  /// Per-source and keyed by token so a second source needing one (Anime Skip,
  /// in the skip family) reuses this instead of adding another pair of methods.
  /// Stored in the local settings table in plain text: a MAL/Anime Skip client
  /// ID identifies an APPLICATION, not a person, and grants no access to any
  /// account — it is not a password. It is never logged.
  ///
  /// No runtime path reaches either method today: the only callers sit behind
  /// `requiresClientId`, which no shipped source sets while MAL and Anime Skip
  /// are parked. Kept deliberately — see `docs/multi-source-plan.md`.
  Future<String?> loadSourceClientId(String token);
  Future<void> setSourceClientId(String token, String? clientId);

  /// User's SKIP-source order and on/off flags, top first. Separate from the
  /// metadata order: the two families answer different questions, fail
  /// independently, and are ordered independently.
  Future<List<SourcePreference>> loadSkipSourceOrder();
  Future<void> setSkipSourceOrder(List<SourcePreference> order);

  /// Ignore any skip window shorter than this. Default zero (no filter).
  ///
  /// An opening runs about ninety seconds, so a five-second "skip" is almost
  /// always a source having mistaken something else for a theme.
  Future<Duration> loadMinSkipLength();
  Future<void> setMinSkipLength(Duration value);

  /// Cross-check skip sources against each other. Default false.
  ///
  /// Costs more — every enabled source is asked instead of stopping at the
  /// first with data — and buys a confidence verdict per window, which gates
  /// automatic skipping.
  Future<bool> loadCorroborateSkips();
  Future<void> setCorroborateSkips(bool enabled);

  /// OP/ED skip mode. Default [SkipMode.button].
  Future<SkipMode> loadSkipMode();
  Future<void> setSkipMode(SkipMode mode);

  /// Watched-threshold as time-from-end (0:00 = auto-watched off). Default
  /// [watchedThresholdDefault]; always clamped to `[0, watchedThresholdMax]`.
  Future<Duration> loadWatchedThreshold();
  Future<void> setWatchedThreshold(Duration value);

  /// Missing-episodes feature (ghost tiles / Hidden tab / hidden-aware counts).
  /// Default true.
  Future<bool> loadMissingEnabled();
  Future<void> setMissingEnabled(bool enabled);

  /// The airing indicator on the episode-count line ("Ep 9 · in 3d",
  /// "Ep 8 out"). Default true. Per-show mutes live in ShowPreferences.
  Future<bool> loadAiringEnabled();
  Future<void> setAiringEnabled(bool enabled);

  /// Global "Hide next episode". Default false. [setHideNextEpisode] is a master
  /// apply-to-all: it persists the flag AND overwrites every per-show value.
  Future<bool> loadHideNextEpisode();
  Future<void> setHideNextEpisode(bool hidden);

  /// Homepage continue-watching sidebar visible. Default true.
  Future<bool> loadShowContinueWatching();
  Future<void> setShowContinueWatching(bool show);

  /// Homepage search bar visible. Default true.
  Future<bool> loadShowSearchBar();
  Future<void> setShowSearchBar(bool show);

  /// Theater rail width (fraction of total); the theater clamps to drag bounds.
  Future<double> loadRailFraction();
  Future<void> setRailFraction(double fraction);

  /// Continue-watching panel width in LOGICAL POINTS (absolute, not a fraction
  /// of the window — see `LibraryLayoutConfig.panelWidth`).
  Future<double> loadPanelWidth();
  Future<void> setPanelWidth(double width);

  /// Everything Settings › Scripts holds about Fetch — the script, its
  /// approved hash, the destination folder, the fence's allow-list and the two
  /// flags — as one value. Defaults: nothing chosen, fence on.
  Future<FetchSettings> loadFetchSettings();

  /// Choose (or clear, with null) the Fetch script. [approvedHash] is the
  /// SHA-256 the user approved; a script set without one is not ready.
  /// [searchMode] is what that approved text declared, recorded with the pin.
  Future<void> setFetchScript(
    String? path, {
    String? approvedHash,
    bool searchMode = false,
  });

  /// The library folder fetched files land in; null clears it.
  Future<void> setFetchDestination(String? path);
  Future<void> setFetchAllowList(List<FenceRule> rules);
  Future<void> setFetchFenceEnabled(bool enabled);
  Future<void> setFetchMuteNonVideo(bool mute);

  /// Every PREFERENCE back to its shipped default, in one transaction: the
  /// toggles, the skip settings, both source orders, the layout sizes, the
  /// Fetch script with its approval, destination and allow-list, and —
  /// because the master switch owns both halves — every show's own
  /// next-episode choice, as `setHideNextEpisode(false)` would. Kept: anything
  /// that is not a preference and happens to share the store (a pasted
  /// client ID is a credential; the library's identity counter is identity).
  Future<void> resetToDefaults();
}
