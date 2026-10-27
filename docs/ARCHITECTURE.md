# AniLocal — Architecture (read this first)

New here? This is the **front door**: read it once and you'll know how the code
is shaped, where things live, and what you must not casually "clean up." It links
to the detailed docs rather than repeating them.

> **What AniLocal is:** a light, offline-first, distributable **macOS** desktop
> anime player. It scans your folders, identifies files by parsing their names,
> enriches them from an ordered list of metadata sources (**AniList** by default —
> public API, no account), caches everything
> locally (Drift/SQLite + art files), and plays via **libmpv** (media_kit). No
> server, no account — point at a folder and go.

---

## The one rule that shapes everything: the layers

```
        ┌─────────────────────────────────────────────────────┐
  UI    │  lib/ui  — Flutter widgets. Reads domain models via  │
        │  repository INTERFACES only. Knows nothing of AniList,│
        │  Drift, or the scanner.                               │
        └───────────────────────────┬─────────────────────────┘
                                     │  domain models + repository interfaces
        ┌────────────────────────────▼────────────────────────┐
 DOMAIN │  lib/domain — pure. models/ (Series, Episode, …) +    │
        │  repositories/ (interfaces). Depends on nothing but   │
        │  itself + equatable.                                  │
        └───────────────────────────┬─────────────────────────┘
                     implements      │
        ┌────────────────────────────▼────────────────────────┐
  DATA  │  lib/data — the concrete world. cache/ (Drift, the    │
   +    │  PRIMARY read path) · scanner/ · folders/ · crossmap/ │
  SYNC  │  · metadata/ (the seam) + anilist/ kitsu/ jikan/ mal/ │
        │  · skip/ (the seam) + aniskip/ chapters/.             │
        │  lib/sync — the fill pipeline (scan → identify →     │
        │  fetch → write cache). lib/playback — owns the        │
        │  media_kit Player/VideoController.                    │
        └───────────────────────────────────────────────────── ┘
```

**The hard seam (seam #1) — and it holds with ZERO leaks today, a real strength:**
**nothing in `lib/ui` imports an AniList, Drift, or scanner type.** The UI talks
to repository *interfaces* (`lib/domain/repositories`) and domain *models*
(`lib/domain/models`) only. If you're about to `import '../data/...'` from a
widget, stop — you're breaking the invariant the whole design rests on. (The one
sanctioned exception: player widgets hold a media_kit `Player`, which is infra,
not a data-layer type.)

**Why it matters:** the cache is the primary read path, so **the UI never waits
on the network** — online vs offline is invisible to it. AniList is *enrichment
at scan/refresh time*, never a read-path dependency.

**The five seams are defined in ONE place — `CLAUDE.md` ("Architecture — the
seams").** Read them there; they are not restated here or in `ROADMAP.md`,
because when they were, seam #3 drifted into saying two contradictory things.
Stage history + the distribution track: **`ROADMAP.md`**. The source-pluggability
program and what is parked: **`docs/multi-source-plan.md`**.

---

## If you're looking for X, it's in Y

| Looking for… | It's here |
| --- | --- |
| **App wiring / who-implements-what** | `lib/main.dart` — the composition root. Read it; it's short and heavily commented. |
| **Domain models** (Series, Episode, Titles, SkipRange, ShowPreferences, …) | `lib/domain/models/` |
| **Repository interfaces** (the UI's whole API surface) | `lib/domain/repositories/` (8: library, watch-state, source-selection, watch-order, missing-episodes, show-preferences, settings, fix-match) |
| **The database / tables** | `lib/data/cache/cache_database.dart` (Drift, **schema v23**; 11 tables + 3 indexes) |
| **Migrations** | `lib/data/cache/cache_migrations.dart` — a `part` of the database file: the whole v2→v22 ladder as `upgradeCache`, one transaction, comments narrate each step |
| **The one error state, the one dim message, the one snackbar voice** | `lib/ui/widgets/xp_error_state.dart` (`XpErrorState`), `xp_message.dart` (`XpMessage`), `notices.dart` (`showNotice`/`showFailure`/`showWriteFailed`, `kNotice*` durations), `copy_diagnostics.dart` |
| **The library page's whole-page states** | `lib/ui/library/library_states.dart` (`NoSearchResults`, `LibraryLoadError`, `LibraryEmptyState`) |
| **The show page's list logic** (search match, rows) | `lib/ui/series_detail/episode_rows.dart` — pure, tested without a widget |
| **Airing: is a show still airing, is an episode out** | `lib/domain/airing.dart` (`airingStateFor`, `airedThroughFor`, `kAiringGrace`) — pure, against an injected clock; `AiringStatus` in `lib/domain/models/airing_status.dart`; the scan's phase 4 and `needsAiringCheck` in `lib/sync/library_sync.dart`; `CacheDatabase.updateAiring` (writes nulls on purpose); the line itself is `lib/ui/widgets/airing_label.dart` |
| **Cache → domain mapping + all reads/writes** | `lib/data/cache/drift_library_repository.dart` (one class implements six of the interfaces — see below) |
| **The read path** (what a screen loads) | `LibraryRepository.snapshot()` → `LibrarySnapshot` (`lib/domain/models/library_snapshot.dart`): ONE materialisation per library reload — series, episodes, continue-watching, each show's furthest-watched position (from watch rows, which outlive a deleted file), unmatched count, hidden, folder count. The card's and the show page's ONE action (Continue / Next / Fetch / Scan) is derived from it by `episodeActionFor` (`lib/domain/watch_order.dart`) — the single rule. Single-show reads (`episodesFor`, `nextEpisode`, `seriesById`) are indexed per-series queries, independent of library size. Numbers in `docs/performance.md` |
| **Scan progress, Stop, "is a scan running"** | `lib/ui/scan_control.dart` (`ScanControl`, one per app, read by every header) ← `SyncProgress`/`SyncCancellation` in `lib/domain/models/sync_control.dart` |
| **What runs off the UI isolate** | The folder walk + stats (`FileSystemFolderScanner.statVideoFiles`, `Isolate.run`) and the chapter reads (`ChapterReader.read`). Plain `dart:io` crosses the boundary; nothing else in the pipeline is isolated, by measurement (`docs/performance.md` → "The scan's floors") |
| **A source that cannot be reached** | `lib/sync/source_health.dart` — the per-run circuit breaker (two transport failures → not asked again this run); `SyncSummary.sourcesDown` names it |
| **Folder health** (missing vs denied), **folder refusal** | `lib/data/folders/folder_health_probe.dart` (`FolderHealthProbe` — ONE pass, three results published together; denied means unreadable now), `lib/data/folders/folder_health_monitor.dart` (`FolderHealthMonitor` — WHEN the probe runs: launch, scan start/end, a 30 s timer between scans, `refresh()`; every pass through ONE ingest point, diffed into `FolderAvailabilityChange`s — the hook for alerts / auto-scan / live switch-back, surfaced as `LibraryServices.folderChanges`), `lib/domain/folder_health.dart` (`seriesUnavailable`, `FolderAccessState`, `diffFolderHealth`), `lib/domain/models/folder_refused.dart` (`folderRefusal`; `normalizeFolderPath` is in `lib/domain/paths.dart` — duplicates and nesting are refused at add time); the three-state `FolderAccess` in `lib/data/folders/`. Both session caches (volume mount, confirmed TCC root) re-check before answering |
| **Unmatched files, fix-match** | Settings › Unmatched (`lib/ui/settings/panels/unmatched_panel.dart`); the one fix-match flow every host uses is `lib/ui/fix_match_flow.dart` (`fixMatchFor`); the page is `fix_match_screen.dart`; writes in `lib/sync/fix_match_service.dart` |
| **Platform seams** (what is macOS's and where the other platforms plug in) | Four, all chosen at the composition root (`lib/main.dart`): `Fence` (`MacSandboxFence` on macOS, `NoFence` elsewhere — `lib/data/fetch/fence.dart`, the OS restriction a Fetch script runs inside), `VolumeResolver` (`DiskutilVolumeResolver` on macOS, `NoVolumeResolver` elsewhere — `lib/data/folders/volume_resolver.dart`), `FolderAccess` (`TccFolderAccess` / `PermissiveFolderAccess` — `folder_access.dart`), and the window channel (`WindowChrome.isNative`, `lib/ui/window_chrome.dart` — every call a no-op off-macOS, `kTrafficLightInset` 0 there). `MediaRemote` already worked this way. Paths: `lib/domain/paths.dart` (`basenameOf`, `normalizeFolderPath`, `isUnderPath`, `relativeTo`, `splitLast`) take either separator; `normalizeFolderPath` is the one normaliser the others measure against. `Diagnostics.revealLogFolder` switches on the OS. Outside these seams only `MediaRemote` (`Platform.isMacOS`, same pattern) and the TCC deep-link (`open x-apple.systempreferences:`) touch the platform. |
| **Keyboard shortcuts** (the player's keys, ⌘,) | `lib/ui/theater/controls/player_shortcuts.dart` is the ONE key map; `shortcut_labels.dart` turns it into the words Settings › About › Keyboard shows (`shortcutReference`). ⌘, and the menu bar's Settings… item meet in `AppShell._requestSettings` → `HeaderController.openSettings` — the top page's own ⚙ action, absent where the ⚙ is absent. Native half: `MainFlutterWindow.openSettings(_:)` → `settingsRequested` → `WindowChrome.onSettingsRequested` |
| **Dialogs vs the fullscreen Escape backstop** | `lib/ui/shell/modal_depth_observer.dart` — counts non-page routes; `AppShell` yields Escape while one is up |
| **Quitting** | `WindowChrome.addQuitHook` (`lib/ui/window_chrome.dart`) ← the runner's `applicationShouldTerminate` (`.terminateLater`, asks Dart, 2.5 s fallback). Hooks today: the player's position (awaited), scan cancellation, the log flush. The runner is also the single-instance guard |
| **The data folder** (where it is, how big, resetting it) | `lib/data/cache/cache_connection.dart` (`dataDirectory`, `cacheDatabaseFile`, `coverArtDirectory`, `logsDirectory`; `quarantineCacheDatabase` moves the index AND `art/` under one stamp), `cache_footprint_measure.dart` (`measureCacheFootprint`, the walk on `Isolate.run`) → `CacheFootprint` + `formatBytes` (`lib/domain/models/cache_footprint.dart`); injected into the UI as closures on `MaintenanceActions` (`lib/ui/settings/settings_actions.dart`); the two doors to the reset are `LibraryLoadError` and Settings › Maintenance, sharing `cacheResetMovedMessage` |
| **"Are you sure?"** | ONE dialog: `confirmAction` (`lib/ui/widgets/confirm_dialog.dart`) — only the confirm button answers yes, Cancel is the lit one; folder Remove, the Next-episode master switch and the resets all ask through it |
| **Errors the user sees** | ONE renderer: `userFacingMessage` (`lib/ui/metadata_failure_message.dart`) over `UserFacingFailure`; dropped futures go through `guarded`/`fireAndForget` (`lib/ui/widgets/guarded.dart`) |
| **Settings** (auto-play, skip mode, watched threshold, layout fractions, the two source orders, the minimum skip length, cross-checking, …) | `lib/domain/repositories/settings_repository.dart` + `lib/data/cache/drift_settings_repository.dart` — ONE injected object |
| **The Settings window** (eight tabs, each one question: Folders · Scripts · Sources · Playback · Display · Unmatched · Maintenance · About) | `lib/ui/settings/settings_window.dart` holds THE category list; one panel per tab in `lib/ui/settings/panels/`; ids in `settings_categories.dart`; the one row widget and its three tiers (label · one-line subtitle · ⓘ) in `setting_row.dart`; the shell in `settings_shell.dart` |
| **Fetch** (a user script fetches a missing episode; source-blind) | The contract: `docs/fetch-script.md`. Domain: `lib/domain/fetch_runner.dart` (the seam the UI sees), `fetch_protocol.dart` (the `anilocal: …` stdout lines, parsed as untrusted text), `fetch_script.dart` (header declarations, the default allow-list), `fetch_arrivals.dart` (the before/after diff), `models/fetch_request.dart` · `fetch_outcome.dart` · `fetch_report.dart` · `fetch_state.dart` · `fetch_settings.dart` · `fence_rule.dart`. Data: `lib/data/fetch/` — `process_fetch_runner.dart` (drains both pipes, closes stdin, SIGTERM then SIGKILL, ASCII-only env, one log line), `fence.dart`, `fetch_facts.dart`, `script_picker.dart`. UI: `lib/ui/fetch_control.dart` (the running state, the twin of `ScanControl`; the two refuse each other), Settings › Scripts in `lib/ui/settings/panels/scripts_panel.dart` + `script_approval_dialog.dart`, `widgets/fetch_output_view.dart` (the one place a script's output is shown). Diagnostics say only whether a script is set (`lib/diagnostics/fetch_diagnostics.dart`) |
| **Watched / resume state** | `WatchStateRepository` (impl in `drift_library_repository.dart`); the single write path is the player's `PlaybackSession` (`lib/ui/theater/zones/playback_session.dart`) |
| **Metadata sources** ("what is this show") | `lib/data/metadata/` — the `MetadataProvider` seam + one adapter per source. The composition root holds ONE ordered list, shared by scan and fix-match |
| **AniList access** | `lib/data/anilist/` (GraphQL client + queries) — the ONLY place; reached solely by its adapter and `main.dart` |
| **Series identity** | `lib/data/cache/series_identity.dart` — the three id bands. `series_id` is AniLocal's OWN surrogate; provider ids live in `series_external_ids`. `CacheDatabase.ensureSeriesId` is the sole minting site |
| **Cross-database id map** | `lib/data/crossmap/` — AniList↔MAL↔Kitsu, so AniSkip doesn't depend on AniList being reachable |
| **OP/ED skip data** | Behind the `SkipProvider` seam: `lib/data/skip/` (contract + the ordered chain), with each source in its own module — `lib/data/aniskip/` (network, MAL-id keyed) and `lib/data/chapters/` (LOCAL: hand-written MKV EBML + MP4 `chpl` parsers, since `ffprobe` can't ship) |
| **"Is this skip window trustworthy?"** | `lib/domain/skip_corroboration.dart` — `resolveEpisodeSkips` (the READ-path resolver: order picks the times, overlap ≥ `kSkipCorroborationMinOverlap` decides trust), and the minimum-length floor |
| **"Is that ~90s chapter an OP?"** | `lib/domain/chapter_skips.dart` — inferred by LENGTH, never position |
| **Metadata sources** | `lib/data/metadata/` is the seam + one adapter per source; the HTTP/JSON for each lives in its own module (`lib/data/anilist/`, `kitsu/`, `jikan/`, `mal/`). Shared failure attribution: `lib/data/http_failure.dart` → `lib/domain/models/metadata_failure.dart` (and its UI copy, `lib/ui/metadata_failure_message.dart`) |
| **Source order + on/off** | `lib/domain/models/source_preference.dart` (`applySourceOrder` — THE ordering rule, shared by scan, fix-match and the two lists on Settings › Sources) + `source_descriptor.dart` (what a row is, in either family) |
| **Filename identification** | `lib/data/scanner/` (parser + matcher, behind an interface — swappable) |
| **The scan/refresh pipeline** | `lib/sync/library_sync.dart` (`sync`, `refreshMetadata`); fix-match writes live in `lib/sync/fix_match_service.dart`. A scan is three phases: placeholders (no network) → identity in committed batches of ten → skips as their own pass after the prune, committed in chunks of 25 |
| **Which copy of an episode plays** | `DriftLibraryRepository._logicalEpisodes` — `_automaticRank` (mounted before unmounted, real before 0-byte, then folder order); a pin is `source_overrides` (folder + file since v22), matched by `Episode.isPinned`. At play time `PlaybackSession._onOpenFailed` falls through to the next copy for an Automatic episode; `retry()` re-opens the episode's own copy |
| **Playback engine** | `lib/playback/playback_controller.dart` (owns the media_kit `Player`, built with `player_configuration.dart`), `media_remote.dart`; the player's decisions are pure functions in `playback_rules.dart`, sequenced by `PlaybackSession` |
| **The player UI** (video, controls, seek bar, rail) | `lib/ui/theater/` — `zones/` + `controls/`. ⚠️ see "Here be dragons" below |
| **Screens** (home/library, detail, fix-match, settings — library folders AND unmatched files live in Settings) | `lib/ui/` (+ `lib/ui/library/`) |
| **The instrument look** (VFD "fine-instrument" theme, Technics SC-CH900) | `lib/ui/theme/` — tokens (`xp_tokens`), widgets (`xp_widgets`), theme (`xp_theme`), readouts (`vfd_readout`, `header_readout`), brand mark (`brand_wordmark`) |
| **The app shell / persistent header** | `lib/ui/shell/` — `app_shell` (the ONE window chrome, mounted above the Navigator in `MaterialApp.builder`), `header_controller` (route-keyed spec stack + spinner grace), `header_scope` (`HeaderPublisher` mixin), `header_spec` |
| **How a shipped feature works, and why** | `docs/feature-log.md` — one paragraph per feature, with the measurements behind each threshold |
| **Tests** | `test/` — one file per subject, grouped; the shared doubles in `test/support/` (ONE fake in ONE place: `FakeLibraryRepository`, `FakeFixMatch`, `FakeSettings`/`RecorderSettings`, `FakeVolumeResolver`, `RecordingPlayer`, `SyntheticLibrary` + `CountingInterceptor` for scale, `kFakeJpeg` for art); pixel goldens of the instrument look in `test/goldens/`; the perf table in `test/perf/` (tagged `perf`, outside the gate, run by `tool/perf.sh`); live harnesses OUTSIDE the gate in `test_live/` |
| **Tooling** | `tool/check.sh` (the gate), `tool/perf.sh` (the read-path table at 600 shows / 8,000 files — prints, asserts only statement counts), `tool/coverage.sh` (a report), `tool/release.sh` (bump → build → sign → notarize → DMG), `tool/sqlite_version_check.sh` (the weekly vendored-SQLite watch), `tool/app_icon.py` (macOS icon set from the uncropped source in `docs/brand/`) |
| **Shared UI shells/components** | `lib/ui/widgets/` — `xp_dialog`, `episode_tile`, `episode_row`, `show_cover`, `multi_select_list`, `xp_reorderable_list` (the ONE priority-list widget — three users: library folders, metadata sources, skip sources) |

---

## Seams & single-source-of-truth conventions

The governing test for any change: **"to change X, how many places must I edit?"
— the answer must be one.** The codebase largely holds to this; imitate it.

- **Composition root:** everything is constructed once in `lib/main.dart` and
  injected. Notably `DriftLibraryRepository` is a single object implementing
  **six** interfaces (library / watch-state / source-selection / watch-order /
  missing-episodes / show-preferences) — because they all share the same
  cache→domain resolution machinery. `DriftSettingsRepository` and
  `FixMatchService` are the other two implementations.
- **Cross-cutting config is ONE injected object, not threaded:** all settings go
  through the injected `SettingsRepository` — never a fan of `load*/set*`
  functions passed screen-to-screen.
- **Reuse before you build.** Shared shells/components are the model: `AppShell`
  (the ONE window chrome — mounted once above the Navigator, so pages publish a
  `HeaderSpec` instead of building their own header — the theater included;
  fullscreen collapses the shell rather than replacing it),
  `XpChassis` (the Material surface content sits on), `XpTitleBar`
  (window chrome), `EpisodeTile`/`EpisodeRow` (episode rows), `ShowCover` (every
  cover), `BrandWordmark`/`HeaderReadout`/`HeaderActionsBar` (the header).
  Before adding a UI element, find the existing one and make it configurable —
  don't fork it. (The header is the worked example, and it is now literally ONE
  widget: `AppShell` constructs the only `XpTitleBar` in the app, above the
  Navigator, and every screen — the player included — feeds it by publishing a
  `HeaderSpec`. There is no window frame on any screen — content is edge-to-edge
  on the chassis — so nothing shifts between the library and the player;
  fullscreen hides the header everywhere. Dialogs keep their own frame, which is
  what makes them read as floating.)
- **One getter for a shared value:** e.g. `Series.displayTitle` (title fallback
  policy in one place). New shared value/format → one getter/util, not inlined
  twice.
- **One materialisation per reload.** A screen loads through `snapshot()` (or
  one per-series read), never five parallel full-table reads; a new thing the
  library page needs is a field on `LibrarySnapshot`, built in the same pass.
  Every reload carries a generation guard, so an older read landing later
  cannot overwrite a newer one.
- **The UI isolate waits on nothing slow.** File walks, stats and chapter reads
  cross to `Isolate.run`; network waits are bounded by `TimeoutClient` and cut
  short by `SourceHealth`; the log writes in batches. A new per-file cost in the
  scan goes in the isolate pass, not in the loop.
- **Fail toward user-in-control** (the role rule from `CLAUDE.md`): navigation
  fails AVAILABLE, information NEUTRAL (a spinner, never a stale specific),
  actions ABSENT (disabled while a scan runs, gone when the file is gone). The
  screen-state tests (`test/screen_states_test.dart`, `boundaries_ui_test.dart`)
  pin the cases the third audit found.
- **The five seams** (UI↔repository, cache-is-read-path, each-source-in-one-module,
  identification-behind-an-interface, **user overrides are sacred**) are spelled
  out in `CLAUDE.md` → "Architecture — the seams." **Seam #5** especially: a
  rescan/refresh (the fill path, `applySync`) NEVER overwrites a manual match
  override, a source pin, a hidden-episode, or a per-show preference — those
  stores have no fill-path writer, and tests enforce it.

---

## ⚠️ Here be dragons — the deliberately-fragile player machinery

The theater/player has code that looks wrong and is **intentionally** that way —
each shape fixes a real crash or input bug. **Do not "clean it up" without first
reading the warnings and reproducing the bug it fixes.** The traps (all warned
at the code site with the exact crash/symptom):

- ~~**`playerIsFullscreen`**~~ — **GONE (Slice 2).** Fullscreen is state, not a
  route, so there is no route-scoped inherited widget to read non-subscribing.
  Don't reintroduce a route-based fullscreen: that route was the precondition
  for the `_dependents.isEmpty` red screen. Guarded by
  `test/player_fullscreen_is_state_test.dart`.
- **Cursor wake-on-move** on `Listener.onPointerHover`, NOT the `MouseRegion`
  (`player_control_bar.dart`) — a `cursor:none` MouseRegion stops firing
  `onHover`.
- **Focus ownership** — the overlay owns its `FocusNode`; the bar is
  `canRequestFocus:false` so controls can't swallow shortcuts.
- **Tooltip-dismiss guard** (`tooltip_dismiss_observer.dart`) — now TWO hooks
  and both are load-bearing: the root-navigator observer, plus
  `TooltipDismissOnResize` (window-metrics). Fullscreen resizes the window with
  no route transition, so the observer alone no longer covers it.
- **Overflow clamps** (`theater_layout.dart`) and **watched-marking guards**
  (`playback_session.dart`: `_thresholdLoaded`, `_markAttempted`; the
  seek-vs-playback heuristic is `shouldMarkFromPlayback` in
  `playback_rules.dart`, with its cadence assumption stated there).
- **The fullscreen window's style mask** (`macos/Runner/MainFlutterWindow.swift`)
  — never assign it in the fullscreen toggle. Doing so rebuilds the window's
  frame view, the window loses key status, and Flutter stops receiving BOTH key
  events and `mouseMoved`: first Escape swallowed, hidden cursor unwakeable.
  This regressed twice. `canBecomeKey` does not save you — it grants
  eligibility, not key status.
  **Accepted limitation:** consequently the fullscreen window keeps macOS's
  ROUNDED CORNERS (the desktop shows through four small arcs). Known, accepted,
  not a bug to fix. The only alternatives are the style mask above (kills input)
  or oversizing the window past the screen (crops the video and the control
  bar) — both trade a cosmetic quirk for a functional cost. The corner-squaring
  call in the runner is a documented no-op on current macOS; read the comment
  there before touching it.

**Before touching the theater, read:**
- `docs/player-regression-checklist.md` — behavior checklist to re-verify after
  any player change.
- `docs/tech-debt-audit.md` §F — the catalogue of these spots and why.
- `docs/player-test-coverage.md` — what's regression-tested vs. manual-verify
  (the harness can't run libmpv, so some player behavior is device-verified).

---

## The detailed docs (this file routes; those explain)

- **`CLAUDE.md`** — always-loaded working rules: the seams, the single-source
  rules, the anti-debt rules, the dependency log, macOS/build notes.
- **`ROADMAP.md`** — stage history (0–6 done, Stage 7+ features) and the
  distribution track (notarization, Windows/Linux, auto-update).
- **`docs/multi-source-plan.md`** — the source-pluggability program: the slice
  ledger, the measured research behind it, and the three PARKED sources whose
  framework is deliberately kept. **Read it before deleting anything that looks
  unreachable** near the source lists.
- **`docs/myanimelist-registration.md`** — MyAnimeList's un-park runbook: the
  registration flow field by field and the live-probed error shapes.
- **`docs/tech-debt-audit.md`** — duplication/single-source findings (some fixed,
  some open) + §F fragile-machinery catalogue.
- **`docs/maintainability-assessment.md`** — the "safe to inherit?" review this
  doc is finding #1 of.
- **`docs/header-architecture-audit.md`** — why the header is one shell + a
  principled theater exception.
- **`docs/player-regression-checklist.md`** / **`docs/player-test-coverage.md`**
  — player behavior + its test coverage.
- **`docs/performance.md`** — the read-path and scan numbers before and after
  the third audit, the machine they were taken on, and the scan's floors.
- **`docs/runtime-walkthrough.md`** — the scripted walkthrough of runtime
  behaviour a human runs against a built app: unplugging, quitting, offline,
  large libraries, VoiceOver, a broken cache.

---

## Build / run / verify

- Run: `flutter run -d macos`
- Check: `tool/check.sh` = `dart format --output=none --set-exit-if-changed` +
  `flutter analyze` + `flutter test --exclude-tags perf`. `tool/perf.sh` runs
  the perf-tagged table separately (it prints numbers; only statement counts
  are asserted). CI (`.github/workflows/ci.yml`) runs exactly
  this script, so green here is green there. The lint set (`analysis_options.yaml`)
  is strict-mode plus the rules for the failure modes this codebase has had —
  dropped futures, uncancelled subscriptions, `dynamic` reaching a cast.
- **Live-API tests: `flutter test test_live/`** — four harnesses (Jikan, Kitsu, the opening-span measurement,
  and the chapter parsers against the whole real library) that hit real services
  and real files. They sit OUTSIDE `test/` deliberately: `flutter test` walks
  `test/` only, and the tag-preset flag that would re-include tagged tests is
  `dart test -P`, which `flutter test` rejects. So `tool/check.sh` never runs
  them — a suite whose result depends on someone else's uptime stops meaning
  anything — but mocked fixtures can only prove we parse what we THINK is
  returned, which is why they exist at all. They fail rather than pass when a
  service never answers, so they can't be vacuously green.
- **Don't auto-launch the app for visual checks** — verify by build + tests;
  leave visual confirmation to a human. (See `CLAUDE.md` → "Verification
  workflow.")
- Native deps (libmpv via media_kit; vendored SQLite) and their offline-build
  caveats are logged in `CLAUDE.md` → "Dependencies."
- **Release:** `tool/release.sh <version>` — the signing and notarization steps
  run only with a Developer ID configured; without one it stops after an
  unsigned Release build with the hardened runtime on. `CHANGELOG.md` is the
  release record; `ROADMAP.md` → "Distribution track" lists what is still open
  (the bundle-id decision, signing, an update path).
