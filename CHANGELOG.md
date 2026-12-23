# Changelog

All notable changes to AniLocal. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/). Until 1.0, a minor bump may change
behaviour; the cache schema migrates forward automatically and never back.

## [Unreleased]

The third audit — runtime behaviour: every screen in every state, a library
ten times the reference one, a drive that unplugs, a quit mid-scan, a network
that answers nothing. `docs/runtime-walkthrough.md` is the human half.

### Added
- **Keep a folder out of the library with a `.ignore` file.** A subfolder
  that contains a file named `.ignore` (empty is fine — the same mark
  Jellyfin and Emby honour) is skipped by Scan with everything below it, so
  other media can share the drive without landing in Unmatched. Files
  already scanned from it leave the library at the next Scan.
- **Fetch: cancel from anywhere, by pressing the button again.** While a
  fetch runs the header carries a **Cancel** tab on every page (it used to
  appear only for a search); the card's strip and the show page's button
  wear a stop icon and a second press cancels. A press within half a second
  of the start is taken for a double-click and ignored. The show page's
  separate Cancel button is gone — the Fetch button is its own Cancel.
- **Fetch: the header readout shows the percentage.** `Fetching Ep 4 · 40%`
  once the script reports progress; its status word shows until then.
- **Fetch: search mode, for a show you have none of.** A script whose header
  says `# anilocal: mode search` adds a **Script** tab to the header, left of
  Scan. Pressing it runs your script in a terminal window — inside the same
  fence — where it can ask what you want and fetch as many files as that
  takes; the tab reads Cancel while the window is open, and afterwards the
  usual report lists what arrived and offers a scan. The facts say
  `"mode": "search"` with no show and no episode (`docs/fetch-script.md`).
  macOS only for now. The fence now lets a script control its terminal
  (`stty`), which a prompt needs. The script's closing words reach the report
  through a file it is given (`reportFile`), and the terminal window closes
  by itself when the run ends well or is cancelled — after an error it waits
  for Return, so the error can be read.
- **Fetch: `# anilocal: terminal`.** A script that may need you — a prompt,
  a link to click — can ask for its ordinary per-episode fetches to open a
  terminal window too, instead of running silently. Same fence, same report,
  same window rule; the card shows "Fetching…" without live progress, since
  the script's output is in the window.
- **Fetch (slice 1 of 3): a script of your own fetches a missing episode.**
  Settings has an eighth tab, **Scripts**, right after Folders: choose a
  script, review its text and what its header asks for, approve it — it is
  pinned by hash, and a changed file drops back to unapproved — pick the
  library folder it fetches into, and see what its last run printed (once,
  here; never in the log). On macOS the script runs inside a **fence**: an
  OS restriction that refuses reads and writes outside the folders you list
  (defaults: the destination and the script's own folder read-write, your
  other library folders and `~/.ssh` read-only). AniLocal passes the facts
  about one episode (`docs/fetch-script.md`) and runs your program; it names
  no source and runs nothing unless you press Fetch. A **Test run** button
  runs the script dry. **Fetch** appears where the next episode is missing:
  on the show card's strip (where "Next: Ep N" sits when the episode is
  here), on the ghost tile's menu, and on the show page's header button,
  with Cancel beside it while it runs. Afterwards a report lists every file
  that arrived — flagged loudly when it is not video or subtitles — with
  Reveal and Delete, and offers "Scan and close". Until that scan runs, the
  card says **Scan**, never a second Fetch. Scanning and fetching wait for
  each other; a scan asked for mid-fetch starts when the fetch ends.
- **One rule for a show's action button.** The card's "Next: Ep N" strip and
  the show page's header button now come from one function over the same
  facts, and "where you are" comes from the watch rows rather than the files
  present — so a show whose watched episodes you deleted still knows its
  next, and a show you are mid-way through episode 1 of offers **Continue**
  instead of nothing.
- **⌘, opens Settings** from every page, and the menu bar's AniLocal ›
  Settings… item does the same — it was a "Preferences…" entry with nothing
  behind it, which beeped. Each page's own post-close behaviour runs, exactly
  as from its ⚙; with Settings already open the key does nothing. **About ›
  Keyboard** lists every shortcut (Space, ← →, ↑ ↓, Esc, ⌘,), derived from
  the player's key map so it cannot drift from what the keys do.
- **The data folder, in Settings › Maintenance:** where AniLocal keeps its
  index, covers, log and id map, with Reveal, and how much disk it takes
  (measured when the page opens, broken down by part). **Reset library
  cache** lives there too, not only on the load-error screen: it asks, says
  exactly what is lost and kept, sets the index AND the covers aside under
  one stamp (a cover left behind would be shown for a different show once
  ids are minted afresh), and then holds at a quit prompt. Refused while a
  scan runs.
- **Reset settings** (Settings › Maintenance): every preference back to how
  AniLocal ships — the toggles, skipping, both source orders, the panel and
  rail widths, and every show's own "Next episode" choice — after a question.
  Your library, watch progress, fix-matches and any client ID you pasted are
  kept. The window re-reads itself on the spot.
- **Two destructive actions ask first.** Removing a folder from Settings ›
  Folders says what leaves the library (its files; shows that live only
  there) and what is kept (everything on disk, watch progress, fix-matches,
  per-show choices) before it does it. The Next episode master switch asks
  before overwriting a show's own choice — and only then; a library where no
  show carries one just flips. Cancel is the lit button in both.
- **A drive that disconnects or reconnects is noticed on its own.** Between
  scans the app checks every library folder about every 30 s; a drive pulled
  while you browse greys its shows and raises the reconnect banner within
  that window, and plugging it back clears both without pressing Scan. The
  check pauses during a scan (the scan checks itself), backs off to five
  minutes while a network share is not answering, and logs each change as
  one `Folder health:` line. No alert or automatic scan yet — those come one
  at a time. No schema change.
- **Airing status on the episode-count line.** A show that is still airing
  shows a dim note with the next episode and when it airs ("Ep 9 · in 3d");
  the moment an episode has aired that is not in your library the note turns
  amber ("Ep 8 out") so a show you follow week to week is not forgotten. The
  flag stays for a week after the finale, and goes when the episode is there.
  Air times come from AniList (Kitsu and Jikan give airing/finished only)
  during a scan — a fourth phase, "Checking airing…", that asks once, batched,
  only about shows that can have changed — and the words are measured against
  your clock when drawn, never stored. While a show airs, missing-episode
  ghosts and the "N of M" tally stop at what has aired. Settings › Display ›
  Airing status turns it off; a show's menu mutes it alone. Cache schema v23.
- A stream that dies mid-play (a drive pulled while an episode runs) shows
  the error with Retry within a few seconds and stays on that episode instead
  of advancing — including when the engine reports nothing at all and the
  frame simply freezes; Retry resumes where playback stopped, on the episode
  that is actually current. A mount that is merely buffering is left alone.
  The notice stays up until playback actually resumes (a seek along the dead
  stream no longer wipes it) and sits in the player's black display well, so
  a failed open and a dead stream look the same.
- **Automatic sources fail over.** When the file an episode plays from cannot
  be opened (an unplugged drive, a 0-byte download), an Automatic episode
  plays the next source at the same position and says which folder it came
  from; a pinned episode shows the error instead. Automatic also prefers a
  source on a connected drive and a real file over a 0-byte one.
- **Pins name the file, not just the folder** (cache schema v22): two files
  of one episode in the same folder are two choices, in the show page's
  picker and the player's Sources menu. Existing pins keep working.
- **Retry** on the "Couldn't play this episode" notice re-opens the episode
  where it was — a replugged drive no longer needs a click off and back.
- **Change source from the player.** The ⚙ menu's Sources section lists an
  episode's sources for a show in several folders; switching re-opens at the
  same position and pins the choice, the same pin the show page offers.
- **Unmatched files live in Settings** as a category with the live count in
  its label; Fix match opens from there. The header's Unmatched tab opens
  Settings on it.
- **Scan progress and Stop.** The header's Scan tab becomes Stop while a scan
  runs; the readout counts `identifying 120/600`, then `metadata`, `skips`.
  Stop keeps every batch already committed. Actions that must not run
  mid-scan (add/remove/reorder folders, Refresh metadata, fix-match Assign)
  are disabled with "Wait for the scan to finish".
- **Folder health at launch.** An unplugged drive or a denied folder shows its
  banner and greys its shows on first paint, not after the next Scan; the
  Folders list marks each row "Not connected" or "Access needed …".
- **Reset library cache** on the "Couldn't open the library cache" panel: the
  file is named, moved aside as `cache.sqlite.broken-<timestamp>` (never
  deleted), and the app quits cleanly to reopen empty.
- **Cmd-Q runs the Dart it needs**: the player's position is committed and
  awaited, the log is flushed, a running scan is cancelled — within two
  seconds, with a native fallback so the app can never refuse to quit.
- **Single instance**: a second launch activates the running app instead of
  sharing its database.
- `docs/performance.md` (measured before/after at 600 shows / 8,000 files) and
  `tool/perf.sh`; `docs/runtime-walkthrough.md`.

### Changed
- **The show page always offers Fetch.** Beside Continue or Next, or alone
  when the block is empty, a second button fetches the next missing episode
  (the lowest one past the furthest watched; the first missing one when
  nothing is watched). The card keeps its single block; the page is where
  Fetch lives.
- **The fetch report's way out depends on what arrived.** Nothing arrived —
  a cancel that got nowhere, a failed run — offers only Close. With arrivals,
  "Scan and close" is lit only when the run completed; after a cancel it is
  offered unlit with the files flagged as possibly incomplete, since a
  stopped copy can leave a truncated video that a scan would file by name.
- **Cancelling a fetch says so.** Pressing Cancel used to leave the button
  live and the header saying "Fetching" for the second or two the runner
  needs to see the script die, drain its output and list the destination.
  Now the header, the card strip, the show page's button and the Scripts
  tab's Running row all read "Cancelling…" at once, and the button is spent.
- **Settings › Scripts is inert while a fetch runs.** Every control on the
  tab — the script, its review, the destination, the folder list, the fence
  and mute switches, Test run — is disabled with "Wait for the fetch to
  finish". The running script was launched with those values; a change
  mid-run would describe a run that never happened.
- **Settings is seven tabs, each the answer to one question.** Folders (what
  you own), Sources (where show information and intro/outro timings come from
  — the two provider lists on one page), Playback (everything the player does
  on its own, with all of skipping together: mode, minimum length,
  cross-check), Display (what the homepage and show pages show), Unmatched,
  Maintenance (Refresh metadata) and About. The Library, Homepage, Metadata
  and Skip tabs are folded in, and the two rows that only jumped to another
  tab are gone. Long explanations moved off the visible surface into each
  row's ⓘ; a library folder is now called a folder everywhere.
- **Minimum macOS is 12 (Monterey).** Flutter 3.47 dropped 10.15 and 11 to
  support Xcode 27; AniLocal builds on Flutter 3.47.5 and the renderer under
  the video is the engine's default (Impeller).
- The code stops assuming macOS: on Windows or Linux the window channel is a
  no-op and the runner's own frame moves the window, folder access is not
  gated, volumes are not bound, and paths with either separator split
  correctly. macOS behaviour is unchanged. Windows and Linux runners build in
  CI; nothing is packaged for them yet.
- One word per button: every "try that again" button says **Retry** (the
  show page said "Try again", the player "Retry") and the scan button says
  **Scan** everywhere (one said "Scan again").
- The player's menu section is "Sources"; the show page says "Choose
  source…" and "N sources". "Copies" is retired from the vocabulary.
- A scan identifies shows in batches of four — the cover-download width — so
  the grid fills in show by show; the skip lookups — the slow part — run as their own phase after
  every show is on screen, with `Identifying skips n/N` progress. Folder health is
  probed again when a scan ends, so a drive pulled mid-scan is greyed by
  that scan.
- The header shows its title and tabs on the first frame (a notification
  raised during the very first build was thrown away, so the header stayed
  empty until the window was resized).
- The scan readout is a short status that fits the display and moves per
  title: `Identifying 12/340`, `Metadata…`, `Identifying skips 120/600`; shows fill in
  as each batch is saved rather than in one sweep at the end; the show page
  and the player follow the scan too. The dot-matrix font gained the
  punctuation real titles carry (the apostrophe was a hole).
- Settings closes on Escape and on a click outside as well as Done; the
  Metadata and Skip lists are read-only during a scan like Folders; a
  pending card says "Identifying…" only while a scan runs.
- Folder health is one probe with three results published together, and a
  category is "denied" only when its folder cannot be read now — the
  Downloads banner no longer flashes for the length of a scan that works.
- The scan reports in one snackbar (summary plus any problem lines), red
  when there is a problem, instead of three queued one after another.
- **The read path is one snapshot per reload** and single-show reads are
  indexed: a library reload at 600 shows went from 231 ms / 29 statements to
  126 ms / 10; a first-scan reload from 3.4 s to 39 ms; a twelve-episode binge
  from 1.06 s of reads to 23 ms. Schema **v21** adds an index on
  `watch_state(updated_at_ms)`; the prune runs once per scan, not per batch.
- **The scan walks and stats folders off the UI isolate**, reads chapters
  there too, and downloads art four at a time. Chapter-read failures log once
  per scan.
- Covers decode at their displayed size; the header marquee rests after three
  passes (hover wakes it); the time readout redraws once a second; every
  dot-matrix readout paints in its own layer; the log writes in batches.
- **Sources that cannot be reached are asked twice, then left alone for the
  run** — for metadata and skip lookups alike — so a blackholed network costs
  minutes, not hours. The scan summary names them and counts skip lookups
  that will be retried. A refused TLS handshake is reported as something
  between you and the service, not as your internet.
- Adding a folder refuses a duplicate or a folder nested with an existing one,
  with the reason; a trailing slash no longer makes a second folder.
- The access banner is cleared by a scan that read every folder in that
  category; the add-time dialog says the folder itself reads. The
  unreadable-folder message tells an unplugged drive ("reconnect") from a
  denied one ("re-add or grant access"). Scan is disabled until a folder
  exists. Settings › Unmatched and About › Licences pop the
  player first; anything pushed over the player pauses it.
- The empty library distinguishes "no folders yet" from "nothing found in
  your folders"; the Licences page has a header; the window remembers its
  frame; Settings reopens on the category you left.
- The app icon is the hand-drawn "AL" monogram; the square source is kept
  uncropped in `docs/brand/` and `tool/app_icon.py` derives the macOS
  rounded-square set from it.

### Fixed
- **A file named only by its episode joins its folder's show.** `3.mp4` in
  a folder called `Magical Explorer` used to be searched as the title "3" and
  filed under whichever show has a 3 in its name. A name with no title of its
  own (`3.mp4`, `Episode 3.mkv`, `S01E03.mkv`) is now read from its folder,
  stepping over a `Season 2` folder; a name that has a title still ignores
  the folder. Files an earlier scan filed that way are corrected by the next
  Scan; a fix-match is left alone.
- **An episode marked unwatched by hand, then watched through, is watched.**
  The hand-set pin used to beat the playback mark too, so a pinned episode
  played to its last second stayed unwatched, listed under Continue watching,
  and its card offered Continue into the credits — pressing it opened the
  file 33 ms from the end and it completed at once. Now watching the episode
  is the stronger statement: the mark applies and the pin dissolves. And a
  saved position within five seconds of the end counts as finished
  everywhere at once — the card says Next, Continue watching leaves it out,
  the tile shows no resume line, and the player starts over.
- A loose language or audio word in a file name (`…_Eng_Dub_-_01_…`, `Title
  Dual Audio - 03`) no longer pollutes the parsed title, so the file
  identifies instead of landing in Unmatched; a title that finds nothing is
  retried without its first word and then without its last; and a file
  already in Unmatched whose name the parser now reads differently is looked
  up again on the next scan (a name it still reads the same way is not).
- A file that failed to open no longer skips the player forward an episode
  (or two): a "completed" from a file that never played is a failed open.
  An error mid-play clears when playback resumes.
- Unplugging a drive mid-session now greys its shows and marks its Folders
  row on the next scan, not only after a relaunch: two session caches (the
  volume's mount point, a confirmed category root) kept a stale positive
  answer for the life of the process.
- Playback resumes after Settings or a dialog closes over the player, if it
  was playing when covered.
- Escape over a fullscreen player with a dialog up closes the dialog first
  instead of leaving fullscreen.
- **Touching a file no longer deletes its fix-match**: an override follows
  the file to its new fingerprint (a re-download, an in-place tag edit, a
  backup restore, a clock change).
- Fix-match writes the series and its overrides in one transaction; a scan
  batch can no longer prune the series between them.
- Progress saved while a placeholder is being identified lands on the real
  series instead of an id nothing prunes.
- A drive pulled during the walk marks its folder unreadable and keeps its
  files, instead of treating the partial listing as removals.
- Nested folders no longer present every file as two copies.
- Symlinked video files are scanned (links to folders are reported, not
  silently skipped).
- A 200 response that is not an image is no longer saved — and reused
  forever — as a cover; unfinished `.part` downloads are collected.
- The show page and the player follow the repository's `Series`: after a
  reassign or a rescan they show the new identity, and a show that left the
  library says so instead of keeping the old title over an empty list.
- Two eternal spinners (Folders, Metadata/Skip panels) on a failed load; the
  theater rail saying "No episodes here yet" while loading; the Unmatched
  screen not reloading the grid on return; dropped futures across the
  settings persists and the detail actions; a raw exception reaching the
  user from Refresh and from the load-error panel; Scan runnable with no
  folders; the TCC banner shown over a scan that worked.

## [0.1.0] — 2026-09-12

The first tagged version: everything built since the June 2026 scaffold, the
point at which the codebase was audited twice end to end and the findings
closed. Not yet signed or notarized — see `tool/release.sh` for what a signed
build needs.

### Added
- **Library**: scans your folders, identifies files by parsing their names,
  enriches them from an ordered, reorderable list of keyless metadata sources
  (AniList, Kitsu, Jikan as fallback-only), caches everything locally and
  works offline. Files appear the moment they are found and identify in the
  background; a lookup failure leaves a named placeholder, never a gap.
- **Multiple folders** with drag-reorder priority; the same episode in several
  folders is one episode with several copies, and a per-episode copy choice
  that survives rescans.
- **Manual fix-match** for anything the parser gets wrong, fingerprint-keyed
  so it survives moves and remounts; sacred across rescans.
- **Stable volume identity**: a removable or network volume that remounts
  under another name is re-found by UUID, with no re-identification.
- **Playback** through libmpv (media_kit): resume, auto-watched at a
  configurable threshold, a sticky manual watched/unwatched mark, Continue
  watching, one VFD-styled control bar in windowed and fullscreen, keyboard
  shortcuts, system media keys and AirPods controls.
- **OP/ED skipping** from two local-first sources — embedded chapter marks
  (parsed by hand from MKV/MP4) ahead of AniSkip — with off / button / auto
  modes, timeline markers, an optional cross-check between sources that
  withholds auto-skip where they disagree, and a minimum skip length.
- **Up Next**: pre-roll countdown and auto-advance within a season.
- **Missing episodes** as ghost tiles, per-episode hide/unhide, a download
  tally per show.
- **Per-show preferences**: cover picture mode (normal / blur / removed) and
  hide-next-episode.
- **Diagnostics**: a log ring, an error screen, and Copy diagnostics in
  Settings → About; a Privacy panel listing exactly what leaves the machine.
- **The VFD "fine-instrument" look** (Technics SC-CH900) with the bundled
  Archivo body font.

### Changed (in the two audit passes, September 2026)
- Migrations are atomic and refuse caches from a newer build.
- Every metadata client shares one HTTP scaffold with retry and Retry-After.
- The scan runs in phases, commits in batches, reports progress and can be
  cancelled; one scan at a time.
- The library grid loads in one pass instead of once per card; disk probes
  left the UI thread; the cache has indexes.
- The player's decisions are pure functions and its sequencing a tested
  session: the outro skip can no longer complete the episode, concurrent
  advances no longer skip one, a rail tap no longer loses the resume point,
  settings changed over the player apply to it, and a file that cannot play
  says so.
- Every custom control is keyboard-focusable and announced as a button.
- The gate runs format, analyze and the whole suite; CI exists.

### Compliance
- GPL-3.0-or-later, with the GPL-2.0 and LGPL-2.1 texts for the bundled media
  stack and the OFL text for Archivo shipped in the bundle and shown in
  Settings → About → Licences, with the warranty disclaimer.

[Unreleased]: https://github.com/pngu-nerf/AniLocal/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/pngu-nerf/AniLocal/releases/tag/v0.1.0
