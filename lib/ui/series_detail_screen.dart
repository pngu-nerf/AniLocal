import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../diagnostics/app_log.dart';
import '../domain/airing.dart';
import '../domain/folder_health.dart';
import '../domain/format_duration.dart';
import '../domain/missing_episodes.dart';
import '../domain/models/episode.dart';
import '../domain/models/episode_list_row.dart';
import '../domain/models/episode_slot.dart';
import '../domain/models/episode_source.dart';
import '../domain/models/series.dart';
import '../domain/paths.dart' show basenameOf;
import '../domain/watch_order.dart';
import '../domain/watch_progress.dart';
import 'access_recovery.dart' show kFilesAndFoldersPath;
import 'fetch/fetch_flow.dart';
import 'fix_match_flow.dart';
import 'library/library_search_bar.dart';
import 'library_services.dart';
import 'routes.dart';
import 'scan_control.dart';
import 'series_detail/episode_rows.dart';
import 'series_detail/missing_episode_tiles.dart';
import 'settings/settings_categories.dart';
import 'settings/settings_window.dart';
import 'shell/header_scope.dart';
import 'shell/header_spec.dart';
import 'theme/xp_tokens.dart';
import 'theme/xp_widgets.dart';
import 'widgets/airing_label.dart';
import 'widgets/download_tally_label.dart';
import 'widgets/episode_action_label.dart';
import 'widgets/episode_tile.dart';
import 'widgets/guarded.dart';
import 'widgets/notices.dart';
import 'widgets/show_cover.dart';
import 'widgets/xp_banner.dart';
import 'widgets/xp_dialog.dart';
import 'widgets/xp_error_state.dart';
import 'widgets/xp_message.dart';

/// Series detail: cover + metadata + the episodes for this series. With the
/// missing-episodes feature on, absent episodes appear as ghost tiles (single)
/// or bundles (consecutive runs), and hidden episodes move to a "Hidden" tab.
/// Each present episode can be played, reassigned, source-switched, or used as a
/// season-split point.
class SeriesDetailScreen extends StatefulWidget {
  const SeriesDetailScreen({
    super.key,
    required this.series,
    required this.services,
    required this.header,
  });

  final Series series;

  /// Every repository and the settings bundle (see [LibraryServices]).
  final LibraryServices services;

  /// Shared header actions (Scan / Unmatched), forwarded so this header is
  /// identical to the home header. The unmatched count it carries is the
  /// value at push time; this screen re-reads it on every reload (a scan from
  /// here can change it) and publishes the live number.
  final HeaderHooks header;

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

/// Why a show's files cannot be reached — see `_unreachable`.
enum _Unreachable { missing, denied }

class _SeriesDetailScreenState extends State<SeriesDetailScreen>
    with HeaderPublisher {
  LibraryServices get _services => widget.services;

  /// The show as LAST READ. Seeded from the push-time value so the hero
  /// paints at once, then re-read on every reload: after a reassign, a split
  /// or a rescan the title, cover, count and picture mode follow. Null once
  /// the repository says the show is gone (pruned, or re-identified under
  /// another id) — the page then says so instead of showing the old identity.
  late Series? _series = widget.series;

  /// Why the show's files cannot be reached right now, or null when they can:
  /// `missing` (its folders' volumes are not mounted — reconnect) or `denied`
  /// (a folder's TCC category is refused — System Settings). Two different
  /// remedies, so two different banners; the old single flag sent a
  /// permission problem to the "reconnect the drive" message.
  _Unreachable? _unreachable;

  List<Episode> _episodes = const [];
  Set<int> _hidden = {};
  bool _missingEnabled = true;
  bool _airingEnabled = true;
  bool _loading = true;

  /// True when the initial load failed (episodes couldn't be read) — shows the
  /// error state with a retry instead of hanging on the spinner.
  bool _error = false;

  bool get _sourcesUnavailable => _unreachable != null;

  /// Which tab of the episode area is showing (false = Episodes, true = Hidden).
  bool _viewingHidden = false;

  /// This show's one action (Continue / Next / Fetch / …) from the shared
  /// rule, over the inputs below — kept so a fetch-state change recomputes
  /// it without a reload.
  EpisodeAction? _action;
  int? _furthest;
  bool _fetchReady = false;

  /// The standing Fetch's target (`nextMissingEpisode`), or null.
  int? _fetchCandidate;

  /// Bundles currently expanded inline into a per-episode hide checklist, keyed
  /// by the bundle's first episode number.
  final Set<int> _expandedBundles = {};

  /// The checked episode numbers per expanded bundle, and per the Hidden tab —
  /// held here so the action buttons (Hide / Unhide) read the live selection.
  final Map<int, Set<int>> _bundleSelection = {};
  Set<int> _hiddenSelection = {};

  final ScrollController _scroll = ScrollController();

  /// Live episode-list search (in-memory, no reload) — mirrors the homepage
  /// library search. Filters whichever list is in front (Episodes or Hidden);
  /// empty query restores the full list.
  final TextEditingController _searchController = TextEditingController();
  String _episodeQuery = '';

  @override
  void initState() {
    super.initState();
    _services.scanning.addListener(_onScanningChanged);
    _services.scan.progress.addListener(_onScanningChanged);
    _services.unmatchedCount.addListener(_onScanningChanged);
    _services.missingFolderPaths.addListener(_onFolderHealthChanged);
    _services.accessIssues.addListener(_onFolderHealthChanged);
    // A fetch's state reaches the header (spinner, title) and this show's
    // action (Fetching for the running episode, Scan once files arrive) —
    // republish and recompute, never a full reload per progress event.
    _services.fetch.state.addListener(_onFetchChanged);
    _services.fetch.arrivedUnscanned.addListener(_onFetchChanged);
    _services.fetch.searchReady.addListener(_onFetchChanged);
    unawaited(_reload());
  }

  void _onFetchChanged() {
    if (!mounted) return;
    setState(() {
      final s = _series ?? widget.series;
      _action = _actionFor(s);
      _fetchCandidate = _candidateFor(s);
    });
  }

  int? _candidateFor(Series series) => nextMissingEpisode(
    series: series,
    furthestWatched: _furthest,
    present: _episodes,
    hidden: _hidden,
    arrivedUnscanned:
        _services.fetch.arrivedUnscanned.value[widget.series.seriesId] ??
        const <int>{},
  );

  /// The standing Fetch, when the block in hand is not already a Fetch and
  /// nothing is fetching (one script at a time; the ghost tiles do the
  /// same). Absent, never disabled.
  int? get _standingFetch {
    final n = _fetchCandidate;
    if (n == null || !_fetchReady || _services.fetching.value) return null;
    final verb = _action?.verb;
    if (verb == ActionVerb.fetch || verb == ActionVerb.fetching) return null;
    return n;
  }

  EpisodeAction? _actionFor(Series series) => episodeActionFor(
    series: series,
    furthestWatched: _furthest,
    present: _episodes,
    hidden: _hidden,
    fetchReady: _fetchReady,
    fetchState: _services.fetch.state.value,
    arrivedUnscanned:
        _services.fetch.arrivedUnscanned.value[widget.series.seriesId] ??
        const <int>{},
  );

  /// A drive plugged in or a permission granted reaches this page without a
  /// reload: the banner and the gating follow the shared folder health.
  void _onFolderHealthChanged() {
    if (mounted) setState(() => _unreachable = _unreachableFor(_episodes));
  }

  @override
  void dispose() {
    _services.scanning.removeListener(_onScanningChanged);
    _services.scan.progress.removeListener(_onScanningChanged);
    _services.unmatchedCount.removeListener(_onScanningChanged);
    _services.missingFolderPaths.removeListener(_onFolderHealthChanged);
    _services.accessIssues.removeListener(_onFolderHealthChanged);
    _services.fetch.state.removeListener(_onFetchChanged);
    _services.fetch.arrivedUnscanned.removeListener(_onFetchChanged);
    _services.fetch.searchReady.removeListener(_onFetchChanged);
    _scanReload?.cancel();
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScanningChanged() {
    if (!mounted) return;
    setState(() {});
    _scheduleScanReload();
  }

  /// The page follows the scan: a reload shortly after each progress report
  /// (debounced — reports arrive per title) and one when the scan ends. It
  /// used to repaint only its header, so a show identified while its page
  /// was open kept the placeholder until the user navigated away and back.
  Timer? _scanReload;
  void _scheduleScanReload() {
    _scanReload?.cancel();
    if (_services.scanning.value) {
      _scanReload = Timer(kScanReloadDebounce, () {
        if (mounted) unawaited(_reload());
      });
    } else {
      unawaited(_reload());
    }
  }

  /// Monotonic run counter: `_reload` is called from ten places (return from
  /// the player, a hide, a settings close, a scan…) and runs overlap; the
  /// older run finishing last must not win.
  int _reloadGeneration = 0;

  Future<void> _reload() async {
    final generation = ++_reloadGeneration;
    try {
      // Independent — the missing-episodes setting doesn't gate WHICH episodes
      // exist, only whether gaps are surfaced — so they wait together instead
      // of one after the other. `hiddenEpisodes` below is NOT parallelised with
      // them: it genuinely depends on `enabled`.
      final (
        enabled,
        eps,
        series,
        airingEnabled,
        furthest,
        fetchSettings,
      ) = await (
        _services.settings.loadMissingEnabled(),
        _services.repository.episodesFor(widget.series.seriesId),
        // LIVE: the show itself, not the push-time snapshot.
        _services.repository.seriesById(widget.series.seriesId),
        _services.settings.loadAiringEnabled(),
        // From the watch rows, which outlive a deleted file — the card
        // uses the same fact from the snapshot.
        _services.watchOrder.furthestWatched(widget.series.seriesId),
        _services.settings.loadFetchSettings(),
      ).wait;
      // Fetch needs the placeholders feature (its tile), an approved script
      // and a destination that is still a library folder.
      final fetchReady =
          enabled &&
          _services.fetch.available &&
          fetchSettings.isReady &&
          (await _services.repository.watchedFolders()).any(
            (f) => f.path == fetchSettings.destination,
          );
      // The feature never applies to a not-yet-identified placeholder (no
      // episode count, synthetic negative id) — treat it as nothing hidden.
      final hidden = (!enabled || (series?.pending ?? widget.series.pending))
          ? <int>{}
          : await _services.missingEpisodes.hiddenEpisodes(
              widget.series.seriesId,
            );
      // Folder health first (it names the cause); a probe of the files only
      // when the folders are healthy but the files might still be gone.
      var unreachable = _unreachableFor(eps);
      if (unreachable == null && eps.isNotEmpty && !await _anyReachable(eps)) {
        unreachable = _Unreachable.missing;
      }
      if (!mounted || generation != _reloadGeneration) return;
      setState(() {
        _series = series;
        _episodes = eps;
        _hidden = hidden;
        _missingEnabled = enabled;
        _airingEnabled = airingEnabled;
        _unreachable = unreachable;
        _loading = false;
        _error = false;
        _expandedBundles.clear();
        _bundleSelection.clear();
        _hiddenSelection = {};
        if (hidden.isEmpty) _viewingHidden = false;
        _furthest = furthest;
        _fetchReady = fetchReady;
        // The ONE action rule, over the list already in hand — the same
        // function the library applies to every card from its snapshot.
        _action = _actionFor(series ?? widget.series);
        _fetchCandidate = _candidateFor(series ?? widget.series);
      });
    } catch (e, stack) {
      // Don't hang on the spinner — surface an error state with retry, and
      // keep the cause so the message has a diagnosis path behind it.
      AppLog.error('Show page: episode load failed', error: e, stack: stack);
      if (!mounted || generation != _reloadGeneration) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  /// The folder-health verdict for [eps]: every source folder unmounted →
  /// missing; any source folder in a denied category → denied; else null.
  /// The same sets the library greys cards from, so the two cannot disagree.
  _Unreachable? _unreachableFor(List<Episode> eps) {
    final folders = <String>{
      for (final e in eps)
        for (final s in e.sources) s.folderPath,
    };
    if (folders.isEmpty) return null;
    final denied = _services.accessIssues.value.toSet();
    if (folders.any((f) => denied.contains(_services.categoryLabelOf(f)))) {
      return _Unreachable.denied;
    }
    if (seriesUnavailable(folders, _services.missingFolderPaths.value)) {
      return _Unreachable.missing;
    }
    return null;
  }

  /// Whether ANY source of any present episode exists on disk. Async and
  /// short-circuiting: the old `existsSync` over every source ran on the UI
  /// isolate, and on an offline SMB/NFS mount it blocked the whole app for as
  /// long as the kernel took to give up.
  static Future<bool> _anyReachable(List<Episode> eps) async {
    for (final e in eps) {
      for (final s in e.sources) {
        if (await File(s.fileRef).exists()) return true;
      }
    }
    return false;
  }

  /// Test hook for the derived value — see test/detail_first_load_test.dart.
  @visibleForTesting
  EpisodeAction? get debugAction => _action;

  /// Test hook: the standing Fetch's target as the page would show it.
  @visibleForTesting
  int? get debugStandingFetch => _standingFetch;

  /// Update the live search query. Also drops transient selection/expansion
  /// state so a checked bundle/hidden selection can't outlive the filtered list
  /// it referred to.
  void _setQuery(String value) => setState(() {
    _episodeQuery = value;
    _hiddenSelection = {};
    _bundleSelection.clear();
    _expandedBundles.clear();
  });

  Future<void> _hide(List<int> numbers) => guarded('hide episodes', () async {
    await _services.missingEpisodes.hideEpisodes(
      widget.series.seriesId,
      numbers,
    );
    await _reload();
  }, onError: _sayWriteFailed);

  Future<void> _unhide(List<int> numbers) =>
      guarded('unhide episodes', () async {
        await _services.missingEpisodes.unhideEpisodes(
          widget.series.seriesId,
          numbers,
        );
        await _reload();
      }, onError: _sayWriteFailed);

  /// The header's ⚙ action — the one door to every setting, Folders included.
  ///
  /// AWAITED: Folders live in this window, and reordering them changes which
  /// copy of a duplicated episode plays; this screen renders those paths, so
  /// it re-reads once the window closes — after ANY visit, since the skip floor
  /// and the missing-episodes toggle are read fresh by `_reload` too.
  Future<void> _openSettings({String? initialCategory}) async {
    await showAppSettingsDialog(
      context,
      settings: _services.settings,
      actions: _services.settingsActions.forScreen(
        onRefreshed: _reload,
        unmatchedCount: _services.unmatchedCount,
        loadUnmatched: _services.repository.unmatchedFiles,
        onFixMatch: (file) async {
          if (await fixMatchFor(context, _services, file) && mounted) {
            await _reload();
          }
        },
      ),
      initialCategory: initialCategory,
    );
    if (mounted) await _reload();
  }

  /// The header's Unmatched tab, here and in the theater this page pushes:
  /// Settings on its Unmatched category, over THIS page.
  Future<void> _openUnmatched() =>
      _openSettings(initialCategory: unmatchedCategoryId);

  /// Header "Scan" on the show page: run the home-provided scan, then reload
  /// this screen's data. No local spinner beyond the shared header one.
  Future<void> _scan() async {
    await widget.header.onScan();
    if (mounted) await _reload();
  }

  /// Fetch one missing episode of this show through the ONE flow; the report's
  /// "Scan and close" runs the home-provided scan, and the page reloads after.
  Future<void> _fetch(int episode) async {
    await fetchEpisode(
      context,
      _services,
      series: _series ?? widget.series,
      episode: episode,
      header: widget.header,
    );
    if (mounted) await _reload();
  }

  HeaderHooks get _header => HeaderHooks(
    onScan: _scan,
    onUnmatched: () => unawaited(_openUnmatched()),
  );

  /// What the fix-match search box is pre-filled with: the show's best title,
  /// as last read.
  String get _fixMatchPrefill {
    final titles = (_series ?? widget.series).titles;
    return titles.romaji ?? titles.english ?? titles.native ?? '';
  }

  void _showReconnectHint() {
    showNotice(
      context,
      _unreachable == _Unreachable.denied
          ? "AniLocal can't read this show's folder. Grant access in "
                '$kFilesAndFoldersPath.'
          : "This show's drive isn't connected. Reconnect it, then try again.",
      replace: true,
    );
  }

  Future<void> _play(Episode e) async {
    // Files-dependent action reflects the disconnected state: don't open the
    // player onto a missing file — hint to reconnect instead.
    if (_sourcesUnavailable) {
      _showReconnectHint();
      return;
    }
    await AppRoutes.theater(
      context,
      services: _services,
      series: _series ?? widget.series,
      episode: e,
      header: _header,
      onSettings: _openSettings,
    );
    unawaited(_reload()); // reflect updated watched / resume position / up-next
  }

  Future<void> _reassignOne(Episode e) async {
    final done = await AppRoutes.fixMatch(
      context,
      services: _services,
      filePaths: [e.fileRef],
      prefillQuery: _fixMatchPrefill,
    );
    if (done == true) unawaited(_reload());
  }

  /// Pick which source a multi-source episode plays from: "Automatic" (folder
  /// priority — the default) or a specific copy (a manual pin that survives
  /// rescans). Switching only changes which file opens — nothing on disk moves.
  Future<void> _chooseSource(Episode e) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final priorityDefault = e.sources.first; // sources are priority-ordered
        return XpDialog(
          title: '${e.displayTitle} — source',
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(
                    e.pinnedSourceFolder == null
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: const Text('Automatic (highest priority)'),
                  subtitle: Text('Plays from ${priorityDefault.fileRef}'),
                  onTap: () async {
                    await _services.sourceSelection.clearSource(e);
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop(true);
                    }
                  },
                ),
                const Divider(height: 1),
                for (final EpisodeSource s in e.sources)
                  ListTile(
                    leading: Icon(
                      e.isPinned(s)
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(s.fileRef),
                    subtitle: s == priorityDefault
                        ? const Text('default')
                        : null,
                    onTap: () async {
                      await _services.sourceSelection.selectSource(e, s);
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      }
                    },
                  ),
              ],
            ),
          ),
          actions: [
            XpButton(
              label: 'Close',
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
          ],
        );
      },
    );
    if (changed == true) unawaited(_reload());
  }

  Future<void> _splitFromHere(Episode from) async {
    // Split from THIS episode onward — resolved by the episode's real position
    // in the full (unfiltered) list, not a filtered row index, so a search that
    // reorders/omits rows can't split the wrong range.
    final start = _episodes.indexOf(from);
    final range = _episodes
        .sublist(start < 0 ? 0 : start)
        .map((e) => e.fileRef)
        .toList();
    // Real prior-season count: this show's episode count (fallback to the
    // split point minus one). Never hardcoded.
    final prior = (_series ?? widget.series).episodeCount ?? (from.number - 1);
    final done = await AppRoutes.fixMatch(
      context,
      services: _services,
      filePaths: range,
      prefillQuery: _fixMatchPrefill,
      isSplit: true,
      priorEpisodeCount: prior,
    );
    if (done == true) unawaited(_reload());
  }

  // --- Tiles ----------------------------------------------------------------

  /// A present (in-library) episode tile, rendered from the [e] carried by its
  /// row — NOT a positional index into `_episodes` (which is wrong once a search
  /// filters the list). Tap plays [e]; split resolves [e]'s real position.
  Widget _episodeTile(Episode e) {
    final multi = e.hasMultipleSources;
    // A pending placeholder can't be source-pinned (no real identity to key a
    // pin to) — it always plays the automatic source. Show the source count,
    // but not the picker.
    final pinnable = multi && !(_series ?? widget.series).pending;
    final subtitle = [
      basenameOf(e.fileRef),
      if (multi) '${e.sources.length} sources · playing ${e.fileRef}',
      if (!e.watched && hasResumePoint(e.resumePosition, e.duration))
        '▸ resume ${formatDuration(e.resumePosition)}',
    ].join('\n');

    // The SHARED episode tile (same as the theater rail); this list keeps the
    // now-playing affordance OFF and passes a filename/resume subtitle as the
    // detail slot, with the watched mark, source picker, and per-episode menu
    // in trailing. Tap opens the player.
    return EpisodeTile(
      number: e.number,
      title: e.displayTitle,
      onTap: () => _play(e),
      detail: Text(
        subtitle,
        style: const TextStyle(color: Xp.textDim, fontSize: Xp.fontSizeCaption),
      ),
      trailing: [
        const SizedBox(width: Xp.spaceS),
        if (e.watched)
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 2),
            child: Icon(Icons.check_circle, size: 18, color: Xp.accent),
          ),
        if (pinnable)
          IconButton(
            tooltip: '${e.sources.length} sources — choose…',
            icon: Badge(
              label: Text('${e.sources.length}'),
              child: const Icon(
                Icons.layers_outlined,
                color: Xp.text,
                size: 20,
              ),
            ),
            onPressed: () => _chooseSource(e),
          ),
        _episodeMenu(e, pinnable: pinnable),
      ],
    );
  }

  /// The per-episode three-dots menu for a REAL (owned) episode: the sticky
  /// Mark-as-Watched toggle, then a "Reassign Show" submenu holding the two
  /// pre-existing reassign actions, then the source picker for multi-source
  /// episodes. NO hide option — hiding is a MISSING-episode-only concept (it
  /// suppresses a ghost/gap tile); you can't hide an episode you actually have.
  Widget _episodeMenu(Episode e, {required bool pinnable}) {
    return MenuAnchor(
      builder: (context, controller, _) => IconButton(
        icon: const Icon(Icons.more_vert, color: Xp.text),
        tooltip: 'Episode options',
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(
            e.watched ? Icons.remove_done : Icons.done_all,
            size: 18,
          ),
          onPressed: () => _toggleWatched(e),
          child: Text(e.watched ? 'Mark as Unwatched' : 'Mark as Watched'),
        ),
        SubmenuButton(
          leadingIcon: const Icon(Icons.swap_horiz, size: 18),
          menuChildren: [
            MenuItemButton(
              onPressed: () => _reassignOne(e),
              child: const Text('Reassign Episode'),
            ),
            MenuItemButton(
              onPressed: () => _splitFromHere(e),
              child: const Text('Reassign This and All Following Episodes'),
            ),
          ],
          child: const Text('Reassign Show'),
        ),
        if (pinnable)
          MenuItemButton(
            leadingIcon: const Icon(Icons.layers_outlined, size: 18),
            onPressed: () => _chooseSource(e),
            child: const Text('Choose source…'),
          ),
      ],
    );
  }

  /// Sticky manual watched-override toggle. Flips the episode's watched flag via
  /// the durable per-episode override (wins over the threshold, survives re-entry
  /// + refresh); progress/resume is untouched.
  Future<void> _toggleWatched(Episode e) => guarded('mark watched', () async {
    await _services.watchState.setWatchedManual(e, watched: !e.watched);
    await _reload();
  }, onError: _sayWriteFailed);

  void _sayWriteFailed(Object e) {
    if (mounted) showWriteFailed(context, e);
  }

  @override
  Widget build(BuildContext context) {
    publishHeader();
    final series = _series;
    if (series == null) return _goneState();
    return _content(series);
  }

  /// The show left the library while this page was open — pruned by a
  /// rescan, or every file re-identified under another show. Information
  /// fails NEUTRAL: say so, offer the way back; never keep showing a title
  /// and a cover the library no longer has.
  Widget _goneState() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'This show is no longer in your library.',
          style: TextStyle(color: Xp.text, fontSize: Xp.fontSizeTitle),
        ),
        const SizedBox(height: Xp.spaceS),
        const Text(
          'Its files were removed or matched to another show.',
          style: TextStyle(color: Xp.textDim, fontSize: Xp.fontSizeBody),
        ),
        const SizedBox(height: Xp.spaceL),
        XpButton(
          icon: Icons.arrow_back,
          label: 'Back to library',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    ),
  );

  @override
  HeaderSpec buildHeaderSpec() => HeaderSpec(
    // A neutral, TRUE title while the show is gone: the old name would claim
    // a page the library no longer has.
    title: _series == null
        ? 'Not in library'
        : _services.scanning.value
        ? scanningTitle(_services.scan.progress.value)
        : _services.fetching.value
        ? fetchingTitle(_services.fetch.state.value)
        : _series!.displayTitle,
    actions: AppActions(
      scanning: _services.scanning.value,
      fetching: _services.fetching.value,
      unmatchedCount: _services.unmatchedCount.value,
      onScan: _scan,
      onUnmatched: () => unawaited(_openUnmatched()),
      onSettings: _openSettings,
      progress: _services.scan.progress.value,
      onStopScan: _services.scanning.value ? _services.scan.stop : null,
      onSearch: _services.fetch.searchReady.value ? _search : null,
      searching: _services.fetch.searching,
      onCancelSearch: _services.fetch.cancelSearch,
    ),
  );

  /// The header's Script tab: the Fetch script in search mode.
  Future<void> _search() => searchWithScript(context, _services, onScan: _scan);

  ({
    List<Episode> eps,
    Set<int> hidden,
    int? count,
    int? aired,
    List<EpisodeSlot> slots,
  })?
  _slotsMemo;

  List<EpisodeSlot> _slotsFor(
    List<Episode> eps,
    Set<int> hidden,
    int? count,
    int? aired,
  ) {
    final m = _slotsMemo;
    if (m != null &&
        identical(m.eps, eps) &&
        identical(m.hidden, hidden) &&
        m.count == count &&
        m.aired == aired) {
      return m.slots;
    }
    final slots = computeEpisodeSlots(
      present: eps,
      hidden: hidden,
      episodeCount: count,
      airedThrough: aired,
    );
    _slotsMemo = (
      eps: eps,
      hidden: hidden,
      count: count,
      aired: aired,
      slots: slots,
    );
    return slots;
  }

  Widget _content(Series series) {
    final showMissing = _missingEnabled && !series.pending;
    final effectiveHidden = showMissing ? _hidden : const <int>{};
    // Memoised on its inputs: build runs per keystroke of the episode search,
    // and the slot model is O(episodeCount) allocations — ~4,000 per typed
    // character on a 1,000-episode entry. The inputs change only on reload.
    // While the show airs, the window stops at what has aired: the clock
    // decides, once per build (a memo key, so a passing air time recomputes).
    final now = DateTime.now();
    final aired = airedThroughFor(series, now);
    final slots = _slotsFor(
      _episodes,
      effectiveHidden,
      series.episodeCount,
      aired,
    );
    final tally = computeDownloadTally(
      slots,
      series.episodeCount,
      airedThrough: aired,
    );
    final airing = _airingEnabled
        ? airingStateFor(
            series,
            highestPresent: _episodes.fold(
              0,
              (h, e) => e.anchoredNumber > h ? e.anchoredNumber : h,
            ),
            now: now,
          )
        : null;
    final hiddenSorted = _hidden.toList()..sort();
    final hiddenTabAvailable = showMissing && hiddenSorted.isNotEmpty;
    final q = _episodeQuery.trim().toLowerCase();
    final rows = episodeRowsFor(
      episodes: _episodes,
      hidden: effectiveHidden,
      episodeCount: series.episodeCount,
      showMissing: showMissing,
      query: q,
      slots: slots,
    );
    final visibleHidden = q.isEmpty
        ? hiddenSorted
        : [
            for (final n in hiddenSorted)
              if (episodeMatchesQuery(number: n, query: q)) n,
          ];
    final ready = !_loading && !_error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Unreachable-files banner (cached info stays visible below it). Two
        // causes, two remedies: a missing drive wants a cable, a denied
        // category wants System Settings.
        if (_unreachable == _Unreachable.denied && ready)
          XpBanner(
            icon: Icons.lock_outline,
            message:
                "AniLocal can't read this show's folder — grant access in "
                '$kFilesAndFoldersPath.',
            actions: [
              XpButton(
                dense: true,
                icon: Icons.settings,
                label: 'Open Settings',
                onPressed: () => fireAndForget(
                  'open access settings',
                  _services.settingsActions.sources.onOpenAccessSettings,
                ),
              ),
              XpButton(
                dense: true,
                icon: Icons.refresh,
                label: 'Retry',
                onPressed: _reload,
              ),
            ],
          ),
        if (_unreachable == _Unreachable.missing && ready)
          XpBanner(
            icon: Icons.link_off,
            message:
                "This show's drive isn't connected — reconnect it to play or "
                'change files.',
            actions: [
              XpButton(
                dense: true,
                icon: Icons.refresh,
                label: 'Retry',
                onPressed: _reload,
              ),
            ],
          ),
        Expanded(
          child: XpScrollbar(
            controller: _scroll,
            // Slivers, not a Column inside a ListView: a 1,000-episode show
            // used to build 1,000 tiles on every keystroke of the search.
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(Xp.spaceL),
                  sliver: SliverToBoxAdapter(
                    child: _pageHeader(
                      series,
                      tally,
                      hiddenSorted,
                      ready,
                      airing: airing,
                      now: now,
                    ),
                  ),
                ),
                if (_loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(Xp.spaceXl),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (_error)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: Xp.spaceL),
                    sliver: SliverToBoxAdapter(child: _errorState()),
                  )
                else if (_viewingHidden && hiddenTabAvailable)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: Xp.spaceL),
                    sliver: SliverToBoxAdapter(
                      child: _hiddenView(visibleHidden, q),
                    ),
                  )
                else
                  ..._episodeSlivers(rows, q),
                const SliverToBoxAdapter(child: SizedBox(height: Xp.spaceL)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Cover + titles + metadata + downloaded indicator + Play next + the
  /// Episodes/Hidden toggle + the search field.
  Widget _pageHeader(
    Series series,
    DownloadTally tally,
    List<int> hiddenSorted,
    bool ready, {
    required AiringState? airing,
    required DateTime now,
  }) {
    final hiddenTabAvailable =
        _missingEnabled && !series.pending && hiddenSorted.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cover through the show's picture mode (blur/removed apply here
            // too, consistently with the grid + player).
            XpBevel(
              raised: false,
              color: Xp.well,
              child: SizedBox(
                width: 150,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: ShowCover(
                    imagePath: series.coverImageRef,
                    pictureMode: series.pictureMode,
                    placeholderIcon: series.pending
                        ? Icons.hourglass_empty
                        : Icons.movie_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(width: Xp.spaceL),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (series.titles.romaji != null)
                    Text(
                      series.titles.romaji!,
                      style: const TextStyle(color: Xp.text),
                    ),
                  if (series.titles.native != null)
                    Text(
                      series.titles.native!,
                      style: const TextStyle(color: Xp.textDim),
                    ),
                  const SizedBox(height: Xp.spaceS),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: series.pending
                              ? 'Identifying… (not yet matched)'
                              : [
                                  if (series.format != null) series.format,
                                  if (series.episodeCount != null)
                                    '${series.episodeCount} episodes',
                                  if (series.externalIds.anilist != null)
                                    'AniList #${series.externalIds.anilist}',
                                ].join(' · '),
                        ),
                        // The airing indicator sits on the episode-count
                        // line, the same spans the card composes.
                        if (airing != null) ...[
                          const TextSpan(text: ' · '),
                          ...AiringLabel.spans(
                            airing,
                            now: now,
                            fontSize: Xp.fontSizeBody,
                          ),
                        ],
                      ],
                    ),
                    style: const TextStyle(
                      color: Xp.textDim,
                      fontSize: Xp.fontSizeBody,
                    ),
                  ),
                  if (!series.pending && ready)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: DownloadTallyLabel(tally),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Xp.spaceL),
        if (ready && (_action != null || _standingFetch != null))
          Row(
            children: [
              if (_action case final action?) ...[
                XpButton(
                  icon: EpisodeActionLabel.icon(action.verb),
                  label: EpisodeActionLabel.long(action),
                  onPressed: switch (action.verb) {
                    ActionVerb.resume || ActionVerb.next
                        when action.target != null =>
                      () => _play(action.target!),
                    ActionVerb.fetch => () => unawaited(_fetch(action.episode)),
                    ActionVerb.scan => () => unawaited(_scan()),
                    _ => null,
                  },
                ),
                // A fetch for THIS show is running: the one place to stop
                // it. Once pressed it is spent — the runner takes a moment
                // to see the script die and list the destination.
                if (action.verb == ActionVerb.fetching) ...[
                  const SizedBox(width: Xp.spaceS),
                  XpButton(
                    icon: Icons.stop,
                    label: action.cancelling ? 'Cancelling…' : 'Cancel',
                    onPressed: action.cancelling
                        ? null
                        : _services.fetch.cancel,
                  ),
                ],
              ],
              // The page is Fetch's permanent home: beside Continue/Next, or
              // alone when there is no block, the next missing episode.
              if (_standingFetch case final n?) ...[
                if (_action != null) const SizedBox(width: Xp.spaceS),
                XpButton(
                  icon: EpisodeActionLabel.icon(ActionVerb.fetch),
                  label: EpisodeActionLabel.long(
                    EpisodeAction(verb: ActionVerb.fetch, episode: n),
                  ),
                  onPressed: () => unawaited(_fetch(n)),
                ),
              ],
            ],
          ),
        const SizedBox(height: Xp.spaceM),
        // Episodes header + Episodes/Hidden tab toggle.
        Row(
          children: [
            const Text(
              'Episodes',
              style: TextStyle(
                color: Xp.text,
                fontSize: Xp.fontSizeTitle,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            if (hiddenTabAvailable) ...[
              XpButton(
                dense: true,
                label: 'Episodes',
                selected: !_viewingHidden,
                onPressed: () => setState(() => _viewingHidden = false),
              ),
              const SizedBox(width: Xp.spaceXs),
              XpButton(
                dense: true,
                label: 'Hidden (${hiddenSorted.length})',
                selected: _viewingHidden,
                onPressed: () => setState(() => _viewingHidden = true),
              ),
            ],
          ],
        ),
        const SizedBox(height: Xp.spaceS),
        // Live episode search, pinned below the tab control, above the
        // list — the same component + behavior as the homepage search.
        if (ready)
          LibrarySearchBar(
            controller: _searchController,
            hintText: 'Search episodes',
            onChanged: _setQuery,
            onClear: () {
              _searchController.clear();
              _setQuery('');
            },
          ),
      ],
    );
  }

  /// The error state: a load failure shows this instead of an endless spinner.
  Widget _errorState() => XpErrorState(
    icon: Icons.error_outline,
    headline: "Couldn't load this show's episodes.",
    actions: [
      XpButton(icon: Icons.refresh, label: 'Retry', onPressed: _reload),
    ],
  );

  /// The Hidden tab.
  Widget _hiddenView(List<int> hiddenSorted, String query) {
    // A search that matches no hidden episode reads as a clean empty state,
    // not a blank list.
    if (hiddenSorted.isEmpty) {
      return _emptyState(
        query.trim().isEmpty ? 'No hidden episodes' : 'No episodes match',
      );
    }
    return HiddenEpisodesView(
      hidden: hiddenSorted,
      selected: _hiddenSelection,
      onSelectionChanged: (sel) => setState(() => _hiddenSelection = sel),
      onUnhide: () => _unhide(_hiddenSelection.toList()..sort()),
    );
  }

  /// A clean centered message in a sunken well — used for empty / no-match
  /// episode lists.
  Widget _emptyState(String message) => XpMessage(message, inset: true);

  /// The episode list as slivers inside the sunken well, rows separated by
  /// hairlines; each present tile renders from the Episode its row carries
  /// (never a positional index). Dimmed when the drive is disconnected so the
  /// files-dependent affordances read inert.
  List<Widget> _episodeSlivers(List<EpisodeListRow> rows, String query) {
    if (rows.isEmpty) {
      // Distinguish "nothing here" from "search matched nothing".
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Xp.spaceL),
          sliver: SliverToBoxAdapter(
            child: _emptyState(
              query.trim().isEmpty ? 'No episodes' : 'No episodes match',
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Xp.spaceL),
        sliver: SliverOpacity(
          // Cached list stays visible when disconnected, just dimmed — and
          // INERT: dimming alone left every menu live under a banner saying
          // "reconnect it to change files" (actions fail ABSENT).
          opacity: _sourcesUnavailable ? 0.5 : 1,
          sliver: SliverIgnorePointer(
            ignoring: _sourcesUnavailable,
            sliver: XpInsetSliver(
              sliver: SliverList.separated(
                itemCount: rows.length,
                itemBuilder: (_, i) => _rowTile(rows[i]),
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Xp.divider),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  Widget _rowTile(EpisodeListRow row) => switch (row) {
    PresentRow(:final episode) => _episodeTile(episode),
    MissingSingleRow(:final number) => MissingSingleTile(
      number: number,
      onHide: () => unawaited(_hide([number])),
      onFetch: _fetchReady && !_services.fetching.value
          ? () => unawaited(_fetch(number))
          : null,
    ),
    MissingBundleRow() => MissingBundleTile(
      bundle: row,
      expanded: _expandedBundles.contains(row.first),
      selected: _bundleSelection[row.first] ?? const <int>{},
      onHideAll: () => unawaited(_hide(row.numbers)),
      onExpand: () => setState(() => _expandedBundles.add(row.first)),
      onSelectionChanged: (sel) =>
          setState(() => _bundleSelection[row.first] = sel),
      onCancel: () => setState(() {
        _expandedBundles.remove(row.first);
        _bundleSelection.remove(row.first);
      }),
      onHideSelected: () => unawaited(
        _hide((_bundleSelection[row.first] ?? const <int>{}).toList()..sort()),
      ),
    ),
  };
}
