# Runtime walkthrough

The third audit read the code for how the app behaves **over time and at
scale** — screens in every state, a large library, a drive that unplugs, a
quit mid-scan. Most of it is pinned by tests. What tests cannot settle is the
part that needs a real Mac, a real drive and a real network, and that is this
script. Walk it top to bottom against a built app; report by **step number**.

Each step is `do → expect`. Where a step says *note*, write down what you saw
instead — the exact words on screen are the evidence. Nothing here needs a
debugger; the log is at `~/Library/Application Support/com.anilocal.anilocal/anilocal/logs/app.log`
(Settings › About › Log file › Reveal) and every "Copy diagnostics" pastes it.

**You need:** a folder of anime on the internal disk; a second folder on an
**external drive or network share** you can unplug; a folder under
`~/Downloads` (a TCC-protected category); and, for §J, a way to cut the
network (Wi-Fi off, or a hosts-file blackhole for `graphql.anilist.co`,
`kitsu.io`, `api.jikan.moe`, `api.aniskip.com`).

---

## A. First launch, no cache

Delete or move `~/Library/Application Support/com.anilocal.anilocal/anilocal/` first (keep a copy if
you want your library back afterwards; §M restores it).

- [ ] **A1.** Launch → the window opens zoomed to the visible screen area, header
      reads **Library**, body says **Your library is empty** with **Add your
      first folder**. No spinner, no error, no banner.
- [ ] **A2.** The header's **Scan** tab is greyed; hovering it says *Add a folder
      first (Settings › Folders)*. Clicking does nothing.
- [ ] **A3.** Resize the window, quit (Cmd-Q), relaunch → the window comes back
      at the size and position you left it (not re-zoomed).
- [ ] **A4.** Launch a **second copy** while the first is running (double-click
      the app again in Finder, or `open -n`) → the first window comes to the
      front and no second window appears. *Note:* if a second window opens,
      both are writing one database.
- [ ] **A5.** Launch with a populated library → the header shows
      the title **and** the Scan / Settings tabs on the first frame, with no
      click, double-click or resize needed.

## B. Adding folders

- [ ] **B1.** **Add your first folder** → the macOS open panel appears. Cancel →
      nothing changes, no snackbar.
- [ ] **B2.** Add the internal-disk folder → a scan starts at once: the header
      tab becomes **Stop**, the VFD readout reads `Library · identifying N/M`
      (then `· metadata`, `· skips`), and cards appear as named placeholders
      **before** any artwork — within a second of the scan starting, offline
      or not.
- [ ] **B3.** When it ends, one snackbar: `N scanned · N new (N matched / N
      unmatched) · … · lookups: …` naming the source that answered (AniList,
      or whoever did). No red snackbar.
- [ ] **B4.** Settings › Folders → **Add** the **same folder again** → refused
      with `… is already in your library.` The list is unchanged and the
      folder keeps its position (it used to be silently demoted to last).
- [ ] **B5.** Add a **sub-folder** of a folder already listed → refused: `… is
      inside …, which is already in your library — its files are already
      scanned.` Add the **parent** of a listed folder → refused, naming the
      child and how to proceed.
- [ ] **B6.** Add a folder under **~/Downloads** → macOS may ask
      about Downloads; **deny** it. A dialog says *AniLocal can read the folder
      you just added, but not the rest of Downloads* with **Later / Open
      Settings**. Choose Later → the scan runs and **finds the files** in that
      folder, and **no red "Can't access Downloads" bar appears at any point**
      — not during the scan, not after. (It used to sit between the header
      and the search bar for the length of the scan. It now appears only when
      a folder in that category genuinely cannot be read.)
- [ ] **B7.** Settings › Folders shows every folder with no health note beside
      it while all are reachable.
- [ ] **B8.** Add a folder whose name has **accented or Japanese characters**
      (e.g. `Café アニメ`) with one video inside → it scans and the file
      appears once. Rescan → the summary says `1 unchanged`, not `1 new · 1
      removed`. *Note:* if it churns every scan, that is the NFD/NFC
      divergence the audit could not settle from source — report the exact
      folder name.

## C. A large library: progress, Stop, scrolling

Use the biggest library you have; the numbers in `docs/performance.md` were
measured at 600 shows / 8,000 files.

- [ ] **C1.** Start a scan of the external folder → the
      VFD readout reads `IDENTIFYING 12/340` and the counter moves **per
      title**; shows **fill in with title and art every four titles** (four is
      how many covers download at once — one at a time would only slow the
      art), so the grid fills show by show while the scan runs; then the
      readout reads `IDENTIFYING SKIPS 40/600` and counts through the
      episodes — the long part, after every show is already on screen. The
      Stop tooltip repeats the count; the grid stays scrollable and responsive
      throughout.
- [ ] **C2.** Press **Stop** mid-`identifying` → the scan ends
      within a few seconds; the snackbar ends `· stopped early`; every batch
      already saved keeps its art and title; the rest stay named placeholders
      whose line reads **Not identified yet — scan to retry** (never
      "Identifying…" while nothing is running).
- [ ] **C3.** Scan again → the placeholders resolve (they are retried); nothing
      already identified is re-fetched (the lookup count is only the
      remainder).
- [ ] **C4.** With the scan running, open Settings → in
      **Folders**, Add / Remove / drag-reorder; in **Sources**, both lists'
      checkboxes and drag-reorder; in **Maintenance**, Refresh metadata — all
      disabled, each saying *Wait for the scan to finish*. They come back the
      moment the scan ends, with the window still open.
- [ ] **C5.** Scroll the full grid fast, top to bottom and back → covers appear
      as you pass them and **stay** decoded on the way back (no flicker, no
      re-loading of cards you just saw). Memory in Activity Monitor settles
      rather than climbing on every pass.
- [ ] **C6.** Open a show whose title is wider than the VFD readout → the title
      scrolls across three times, then **rests**. Move the mouse over the
      readout → it scrolls again.
- [ ] **C7.** Type in the library search on the big grid → each keystroke
      filters without a visible pause.
- [ ] **C8.** On a show with 100+ episodes, type in the episode search → same:
      no per-keystroke stall.

## D. Unplugging the drive

Use the external folder from §C.

- [ ] **D0.** *(new)* **While browsing:** unplug (or unmount) the drive and
      **touch nothing** → within about **30 s** (the folder-health monitor's
      poll; up to 35 s) the reconnect banner appears, cards sourced only from
      that drive grey, and Settings › Folders says **Not connected** — no
      Scan pressed. `app.log` gains one line: `Folder health: <path>
      accessible → missing`. *Note* if it takes longer than a minute, or if
      the banner and the greying appear at different moments (they are one
      report; they must land together).
- [ ] **D1.** Then press **Scan** → the banner stays: *the volume "<name>"
      isn't connected. Reconnect it to access this library, then scan again.*
      with a **Scan** button and **no Open Settings** button. Cards sourced
      only from that drive are greyed with their "not connected" line; shows
      also present on the internal disk are not greyed. (Without D0 — a scan
      pressed inside the poll gap — the scan's own start pass raises the same
      banner and greying; the picture is identical either way.) **One** red
      snackbar appears at once, carrying the
      summary line and, under it, `… is not connected — reconnect the drive
      and scan again. Cached items were kept.` — **not** "re-add the folder",
      and not a plain summary first with the warning queued behind it.
- [ ] **D2.** Settings › Folders → that folder's row reads **Not connected**.
- [ ] **D3.** Open a greyed show → the page shows its title, art and every
      episode, dimmed, with the reconnect banner; the episode menu, **Choose
      copy…** and hide actions do **not** respond to clicks on the dimmed
      list.
- [ ] **D4.** Quit and relaunch with the drive still unplugged → the banner and
      greying are there **on first paint**, before you press anything.
- [ ] **D5.** Plug the drive back in and **wait** → within about 30 s the
      banner and the greying clear **by themselves**; `app.log` says `Folder
      health: <path> missing → accessible`; Settings › Folders drops **Not
      connected**. Then press Scan → summary shows `N unchanged · 0 removed`.
      Nothing was re-identified. *(Pressing Scan before the poll lands clears
      them too — the scan's start pass — so a fast finger is not a failure;
      the wait is the point of this step.)* During the scan itself the
      monitor is paused: no `Folder health:` lines land while the header
      shows scan progress.
- [ ] **D6.** **Mid-scan:** start a scan of the external
      folder and unplug the drive at any point while it runs → when the scan
      ends, the cards from that drive are **greyed**, the reconnect banner is
      up and Settings › Folders says **Not connected** — in the SAME scan, not
      the next one (folder health is probed again when a scan finishes). The
      summary shows `0 removed`. If the unplug came after the folders were
      walked, the scan itself reports nothing wrong; that is correct — the
      file list was taken while the drive was there — and the UI still tells
      the truth at the end.
- [ ] **D7.** **Mid-playback:** play an episode from the
      drive (a show with ONE copy), unplug → playback carries on from mpv's
      buffer for a while; when it runs dry the frame freezes, and **within
      about six seconds** *Couldn't play this episode* appears in the **black
      display well** — the same sunken panel the show page's error state sits
      in, opaque, so it looks IDENTICAL whether the frame behind it is black
      (unplug BEFORE opening the episode) or the frozen picture (unplug
      mid-play): one error screen, not two — with *Playback stopped at m:ss —
      the file is no longer readable* **and a Retry button** — on THIS episode, with no
      click anywhere. **It stays up**: seeking along the dead stream, or
      waiting, does not clear it (it used to flicker away on the seek's
      position report and come back six seconds later). It clears only when
      playback actually resumes. The rail does not move. Replug, press
      **Retry** → the SAME episode resumes **where it stopped** and the notice
      goes. Back returns to the show page; the app does not quit or hang. *A
      slow network mount that is merely buffering shows nothing — the file is
      still there, so it is left to buffer.*

## E. Quitting

- [ ] **E1.** Start a scan; press **Cmd-Q** while it is `identifying` → the app
      quits within ~2 seconds. Relaunch → every show identified before the
      quit is there with art; no duplicates; the next Scan picks up where it
      left off. `app.log` ends with the scan's last lines, not mid-word.
- [ ] **E2.** Play an episode, let it run 40 seconds, **Cmd-Q** immediately
      after a seek to a distinctive time (say 12:34). Relaunch → the show's
      card and the Continue watching panel show **that** position, within a
      second (the quit committed it; it used to lose up to a second, or the
      seek entirely).
- [ ] **E3.** Quit from the **Dock menu** and via **⌘Q with a dialog open**
      (Settings window up) → both quit cleanly the same way.
- [ ] **E4.** Force the slow path: make a hook hang is not possible from the UI,
      so instead **log out of macOS** with the app running → the logout
      proceeds (the app never refuses to terminate; the runner's 2.5 s
      fallback guarantees it).

## F. Every source offline

Cut the network (§ "You need"). Add a folder with a few **new** shows.

- [ ] **F1.** Scan → the placeholders appear at once; the scan does **not**
      hang for minutes: after two unreachable lookups per source, the
      remaining titles are skipped for this run. Total time for 20 new titles
      is well under a minute, not 20 × 90 s.
- [ ] **F2.** The summary snackbar ends with `· unreachable: AniList, Kitsu,
      Jikan` (whichever were on), and a second red snackbar says the lookup
      failed and *Your library was kept as-is (nothing removed)*. Nothing was
      marked unmatched; the placeholders stay and are retried next scan.
- [ ] **F3.** If AniSkip alone is blocked (hosts file), the summary adds `· N
      skip lookups failed, will retry` and playback of already-cached
      episodes still offers their skips (the player never touches the
      network).
- [ ] **F4.** Behind a proxy or captive portal that **refuses TLS** (a hotel
      network, or a hosts entry pointing the API at a host with the wrong
      certificate), the red snackbar says *Something on your network blocked
      the request … a VPN, proxy or Wi-Fi portal. The service itself is
      fine.* — not "check your internet".
- [ ] **F5.** Restore the network, Scan → the placeholders resolve.

## G. Fix-match and identity

- [ ] **G1.** Header **Unmatched** → **Settings opens on its
      Unmatched category** (the sidebar entry reads `Unmatched (N)`); pick a
      file → the window closes and the **Fix match** page opens; search,
      **Assign** → back on the library the show's card is there **and** the
      header's Unmatched count is lower, without pressing Scan.
- [ ] **G2.** Rename a file that is on the Unmatched list (in Finder), then
      pick it in Settings › Unmatched → *That file isn't there any more. Scan
      to update the list.* Its Assign is refused the same way from the Fix
      match page.
- [ ] **G2b.** A file whose name carries a loose language word before the
      episode marker (`…_Eng_Dub_-_01_…`, `Title Dual Audio - 03`) identifies
      on Scan without fix-match. A file that was ALREADY on the Unmatched
      list for that reason identifies on the **next Scan** after the parser
      learned the word — the header's Unmatched count drops by one and the
      show's card appears; an Unmatched file whose name the parser still
      reads the same way is NOT looked up again (no network for it).
- [ ] **G3.** On a show page, episode menu → **Reassign Show** to a different
      show → the page's title, art and episode count follow the **new** show
      at once (it used to keep the old identity over the new episodes). Back
      → the library grid reflects it.
- [ ] **G4.** Episode menu → **Reassign This and All Following Episodes** on
      episode 7 → the page splits correctly; the original show keeps 1–6.
- [ ] **G5.** Fix-match a file, then `touch` it in Terminal (or re-download the
      same file), Scan → the correction **survives**: the file is still where
      you assigned it. (This is the override following the file; it used to
      be lost at the next scan.)
- [ ] **G6.** Open a show that lives only in one folder; header Settings ›
      Folders → **Remove** that folder → Done (a scan runs) → the page
      underneath says *This show is no longer in your library.* with a Back
      action, header title *Not in library* — never the old title over an
      empty list.
- [ ] **G7.** Start a scan of a folder with new shows and, **while it is
      identifying**, open one of the placeholders and play it for 30 s. When
      the scan finishes, the show has its real title and art **and** the
      Continue watching entry is on that show with your position (progress
      written to a placeholder mid-scan used to be stranded).

## H. Settings over the player, and other overlays

- [ ] **H1.** Play an episode; open **Settings** from the header
      → playback **pauses** while the window is up; Done, Escape or a click
      outside → playback **resumes** by itself. Pause first, then open and
      close Settings → it stays paused (only what was playing resumes).
- [ ] **H2.** Settings › **Unmatched** from the player → the
      list is in the window; pick a file → the window closes and the Fix match
      page opens over the paused player; Back → the player, still paused
      where it was.
- [ ] **H3.** Settings › About › Licences › **View** → a **Licences** page with
      the header's Back working; opened from the player, same as H2.
- [ ] **H4.** Settings remembers the category you were on when
      reopened in the same session; **Escape**, a **click outside** and
      **Done** all close it. Type `45` into Playback › *Ignore skips shorter than*
      and press Escape with the field still focused → reopen: it reads 45.
- [ ] **H5.** Play an episode, enter **fullscreen**, open
      Settings from the header (leave fullscreen with Escape first if the
      header is hidden, then re-enter with ⛶ and use the player's ⚙ →
      nothing; use the header route instead) — with Settings open over a
      fullscreen player, the first **Escape closes Settings**; the second
      leaves fullscreen.
- [ ] **H6.** Change several settings (skip mode, a Display toggle, drag a
      source in Sources, widen the Continue watching panel), then Settings ›
      Maintenance › **Reset settings** → a question naming what is kept;
      **Reset to defaults** → every row in the window reads its default at
      once and the Sources lists are back in built-in order, without closing
      the window; on Done the panel is its default width without a relaunch.
      Watch progress, fix-matches and the folder list are untouched.
- [ ] **H7.** Settings › Maintenance › **Data folder** → the path is the one
      under Application Support; **Reveal** opens that folder in Finder (not
      its parent). **Size** reads "Measuring…" for a moment, then a total
      with the breakdown; compare with Finder's Get Info on the folder —
      same units, same order of magnitude. With a scan running, **Reset
      library cache** is disabled with *Wait for the scan to finish*; with
      none, it asks (**Cancel** / **Reset and quit**) → after
      confirming, a prompt names where the old cache went and offers only
      **Quit AniLocal**; Escape does nothing. Quit, then look: both
      `cache.sqlite.broken-<stamp>` and `art.broken-<stamp>` carry the same
      stamp. Relaunch → an empty library asking for a folder.
- [ ] **H8.** **⌘,** on the library, on a show page and in the player → the
      same Settings window each time, and on Done each page does what its ⚙
      would (the player re-reads skip mode; the library rescans if a folder
      changed). The menu bar's **AniLocal › Settings…** does the same (it
      used to beep). With Settings already open, ⌘, does nothing; on the
      Licences page (no ⚙) it does nothing. About › **Keyboard** lists
      Space, ← →, ↑ ↓, Esc and ⌘ , — press each in the player and check the
      words match what happened.

## I. A binge

- [ ] **I1.** Start episode 1 of a 12-episode show with auto-play on; let it
      run (or seek to the last 30 s of each) through **all twelve**
      advances → each advance is instant, the rail follows, the EP readout
      updates, no growing lag by episode 12, no dropped frames on the
      transition, memory flat in Activity Monitor.
- [ ] **I2.** During the binge, check Continue watching on the library page
      between episodes (Back, then reopen) → always the current episode and
      position.
- [ ] **I3.** After episode 12, the up-next countdown does **not** appear (no
      cross-season) and the player stays on the ended episode.

## J. Metadata refresh and the window

- [ ] **J1.** Settings › Maintenance › **Refresh metadata** with the network off →
      one red snackbar with the cause and *Your metadata was left untouched*;
      never a raw exception.
- [ ] **J2.** Refresh metadata while a **scan is running** → disabled with
      *Wait for the scan to finish* (never a `SyncAlreadyRunning` string).
- [ ] **J3.** **Airing.** With a show that is airing this season in the
      library and its latest episode present, **Scan** → the header passes
      through *Checking airing…* once; the card's meta line and the show
      page's episode-count line gain a dim podcast note *Ep N · in Xd* (hover:
      the calendar time). The show page's ghosts stop at the last AIRED
      episode, not the season total. Move the latest episode's file out of
      the folder and scan → the note turns amber, *Ep N out* (hover: when it
      aired). Put the file back and scan → dim again. Settings › Display ›
      **Airing status** off → the note is gone everywhere; on again → back.
      The card menu's **Don't flag new episodes** mutes that one show only.
      Wait past a scheduled air time WITHOUT scanning → the note flips to
      amber on its own (the clock decides, not the fetch). A show that
      finished more than a week ago shows nothing.

## K. Symlinks and odd files

- [ ] **K1.** In a library folder, create a symlink to a video **file** stored
      elsewhere (`ln -s`) → Scan lists it once, under the link's name, and it
      plays.
- [ ] **K2.** Create a symlink to a **folder** of videos → its contents are not
      scanned (loops are not followed), and `app.log` has one line naming the
      link as *a link to a folder — not followed*.
- [ ] **K3.** A 0-byte `.mkv` in a folder → it is listed (as an episode of its
      parsed show) and *Couldn't play this episode* when opened; it does not
      break the scan.
- [ ] **K4.** With a show that has the same episode in
      two folders, play it → the player's ⚙ menu has a **Sources** section:
      *Automatic* plus one entry **per file** as `folder › file`, the playing
      one checked. Pick the other source → playback re-opens on that file **at
      the same position** (also for an episode already marked watched — no
      restart from 0); the rail follows; the show page's **Choose source…**
      shows the pin on **that file only** — also on first load, also for a
      pin made before this build (it used to mark every file in the folder).
      Pick a **corrupted** source (a 0-byte file), then a good one → the good
      one starts **where you were**, not from 0. Pick *Automatic* → back to
      the priority default.
- [ ] **K5.** With an Automatic episode whose default
      source is on the external drive and another on the internal disk: unplug
      the drive, open the show → the internal copy is the default now (no pin
      needed). Replug → the drive's copy is the default again. Then, with the
      drive plugged in, start the episode and unplug → the player switches to
      the other source **at the same position, staying on this episode** (the
      rail does not move), with *Playing the source in <folder> instead* over
      the frame for a few seconds; the picker still says Automatic. Replug
      while it plays → the current episode keeps playing from the internal
      copy (switching back live needs a mount watcher, which is on the
      roadmap); the **next** episode, or Retry / a source pick on this one,
      uses the drive's copy again.
- [ ] **K6.** *(new)* A 0-byte `.mkv` beside a good copy of the same episode →
      Automatic plays the good copy; the 0-byte one is listed and pinnable but
      never the default. Pin the 0-byte one on purpose → *Couldn't play this
      episode* with Retry, **and the player stays on that episode** — it never
      skips forward to episode 2 or 3 (it used to). Pick another copy from ⚙
      › Copy → plays.

## L. Accessibility

- [ ] **L1.** Turn on **VoiceOver** (Cmd-F5); Tab through the header → each tab
      is announced by name (Scan, Unmatched, Settings), disabled ones as
      dimmed; the VFD readout's title is read; the grid's cards are read as
      the show title with their meta line.
- [ ] **L2.** In the player, Tab reaches play/pause, the seek bar, volume,
      subtitles, settings and fullscreen in that order; Space toggles play.

## M. A broken cache

Quit the app. In `~/Library/Application Support/com.anilocal.anilocal/anilocal/`, overwrite
`cache.sqlite` with garbage: `echo junk > cache.sqlite` (move the real one
aside first if you want it back).

- [ ] **M1.** Launch → the library shows *Couldn't open the library cache.*,
      a one-sentence reason (no stack trace, no `SqliteException` text), the
      line *The cache is …/anilocal/cache.sqlite*, **Copy diagnostics** and
      **Reset library cache**.
- [ ] **M2.** Reset → the panel says where the broken file was moved
      (`cache.sqlite.broken-<timestamp>`) and offers **Quit AniLocal**. The
      broken file is beside the original in Finder, **not deleted**.
- [ ] **M3.** Quit AniLocal → relaunch → an empty library (§A1). Move your real
      `cache.sqlite` back (or the `.broken-…` copy renamed) to restore.

---

## N. Fetching an episode (a script of your own)

Needs a script — a real executable, not the contract page. The one in
`docs/fetch-script.md` copies from a NAS over SSH; for this walk a short shell script
that reads `destination` and `showDirectory` from `$1`'s JSON (the destination is NOT
in the environment — paths can be non-ASCII), writes an empty `.mkv` named
`<title> - NN.mkv` there and prints `anilocal: status hello` is enough.

- **N1.** Settings › **Scripts** › **Choose…** → pick the script → the approval
  dialog shows its text, "This script asks for:" and the warning; **Cancel** writes
  nothing. Choose again → **Approve and pin** → Status says "Approved and pinned."
  and the folder list fills (destination rw, the script's home rw, other library
  folders r, `~/.ssh` r).
- **N2.** Pick a **Fetch into** folder. Edit the script file (add a comment) →
  reopen Settings › Scripts → Status says "Changed since approval — review it";
  **Review…** → approve again.
- **N3.** **Test run** → the Last run section shows the exit code, what arrived, the
  script's output under the "may include passwords" line. The header spun while it
  ran and said "Test run…".
- **N4.** On the library, a show whose episode N is WATCHED (played past the
  threshold, or marked watched from its tile's menu — the rule steps from the watch
  rows, so a show with episode 1 present but never played offers nothing) and whose
  N+1 is missing → the card's strip says **Fetch: Ep N+1**. Press it → the header says "Fetching Ep
  N+1 · hello", Scan is disabled with "Wait for the fetch to finish" → the report:
  the run line, the arrived file with Reveal and Delete, the output. **Close without
  scanning** → the strip says **Scan**, not Fetch. Press it → after the scan the
  episode is in the library and the strip is **Next: Ep N+1**.
- **N5.** Same from the show page: the header button says **Fetch: Episode N+1**
  and, while it runs, **Cancel** sits beside it. Cancel → the button reads
  **Cancelling…** and is spent, the header says "Cancelling Ep N…", and a
  second or two later the report says "Cancelled" — with only **Close** when
  nothing arrived; with a file, Scan is offered unlit and the file is flagged
  as possibly incomplete. The page also carries a standing **Fetch: Episode
  N** beside Continue/Next (alone when nothing is watched); a show whose block
  is already Fetch shows it once. An ISOLATED missing episode's ghost tile has **Fetch this episode**
  in its ⋯ menu; two or more missing in a row are a bundle, and a bundle's tile
  offers no per-episode Fetch in slice 1 (Fetch all is slice 2), so a show that owns
  only episode 1 has no tile to fetch from — the header button is its Fetch.
- **N6.** A script that writes `notes.txt` beside the video → the report opens with a
  red banner "1 file(s) arrived that are not video or subtitles" and the row says
  "not a video". Settings › Scripts › **Mute non-video warnings** → no banner, the
  row still says what it is. Delete the file from the report (confirm shows its full
  path and size).
- **N7.** Start a fetch, then press the header's **Scan** → "A fetch is running — the
  scan will start when it finishes." → when the fetch ends the scan runs by itself.
  During a fetch, Settings › Folders Remove and Maintenance's two Resets are
  disabled with the fetch sentence, and EVERY control on Settings › Scripts
  is inert — Choose…, Review…, the destination, the folder list, both
  switches, Test run — while its Running row offers the one live thing,
  Cancel.
- **N8.** Fullscreen player, then unplug the destination drive mid-fetch (or point
  the destination at a USB stick and pull it) → within the monitor's poll the fetch
  stops and "The destination is not connected" asks Stop / Retry — over the
  fullscreen player, Escape dismisses it first.
- **N9.** Start a fetch with a script that sleeps, then ⌘Q → the app quits within
  two seconds; the script's process is gone (`ps`).
- **N10.** Settings › Maintenance › **Reset settings** → the confirm names the
  script path; afterwards Scripts shows "None chosen" and no card offers Fetch.

## What to send back

The step numbers that did not match, with the words on screen and, where it
helps, the tail of `app.log`. Steps that pass need no comment. I fix and
re-issue only the steps that changed.
