# Shared libraries, profiles and other clients — the plan, and its holes

> **Status: PROPOSED, not scheduled (2026-12-22).** Nothing here is built and
> nothing here is a decision yet. It is the design discussed before any port,
> written down so the Mac build does not drift away from it, followed by the
> holes found in it (§7). Turning it into work needs a `ROADMAP.md` entry and a
> scope line in `CLAUDE.md` first (§9).

## 1. The goal

One library, many readers. A person's files may live on a NAS, a Mac drive, a
Windows box or a Linux server — often several at once — and be watched from a
Mac, a Windows or Linux desktop, and (later) a phone. Several PEOPLE may share
one NAS, each with their own progress. All of it with no AniLocal server, no
account, and "point at a folder and go" unchanged for the one-person case.

Mobile clients do not stream: they download local copies from a source on
the network and delete them some time after they are watched (§6).

## 2. The principle: the source is the authority, not a device

No device owns the library. **The file source does** — and since files alone
do not carry the user's DECISIONS (a fix-match, a pinned copy, a hidden
episode, how far someone has watched), those decisions are stored WITH the
files, in a small store beside each library folder that every client reads
and adds to. Each device keeps its own local Drift cache as today: the fast
read path, built from the source at scan time. The source is plain storage —
which is what keeps this inside "no server".

The store is **on by default where the folder is writable**, with one switch
per folder to turn it off (a user who does not want app files among their
media). A folder that is off, or read-only, behaves exactly as today (all
user data local to the device). It is not a feature the user operates — see
§5.1.

## 3. The store on the source

```
<library folder>/.anilocal/
  format.json                              { "format": 1 }
  library/<device-id>.json                 facts about the files (§4), as this device knows them
  profiles/<profile-id>/profile.json       { "name": "User 1" }
  profiles/<profile-id>/<device-id>.json   that person's state, as written from this device
```

Rules:

- **One writer per file.** A device writes ONLY files named with its own
  device id. Every client reads all of them and merges. No file is ever
  written by two devices, so nothing needs a lock — which matters because
  locking over SMB/NFS is unreliable, and SQLite's own documentation warns
  against a database on a network filesystem. **No SQLite on the source.**
- **Snapshots, replaced atomically.** Each file is the device's whole current
  state, written to a temporary name and renamed over the old one — never an
  append log (resume points change every few seconds; a log grows forever and
  a reader can catch a half-written tail).
- **Merge by row, latest change wins**, per (show, episode) or per file. The
  local `watch_state.updated_at_ms` already exists for this.
- **Versioned.** `format.json` names the format; a client that does not know
  the major version reads nothing and writes nothing there, and says so. Since
  no device rewrites another's file, an old client can never damage a newer
  one's data.

## 4. What is per library and what is per person

| Per **library** (facts about files — shared by everyone) | Per **profile** (taste — one person's) |
|---|---|
| Fix-matches (`match_overrides`) | Watch state, resume points, manual watched marks (`watch_state`) |
| Source pins (`source_overrides`) — see §7.9 | Hidden episodes (`hidden_episodes`) |
| Identity: which show and episode a file is (§7.4) | Per-show preferences: picture mode, hide Next, airing mute (`show_prefs`) |
| `.ignore` (already a file on the source) | |

If one person fixes a mismatched file, it is fixed for everyone; watching
episode 5 marks it watched only for whoever watched it.

**Never shared, on any source:** app settings, the Fetch script, its approval
hash, the fence rules (§7.12).

## 5. Profiles

- A profile is a **label, not an account**: a random id made once, plus a
  display name ("User 1", "Alice"). No login, no password, no server.
- **One person never sees one.** An implicit default profile exists; the
  picker appears only once a second profile is added. Today's local watch
  state becomes the default profile's.
- A device JOINS a profile by picking one already present on a source; a
  device that has never seen a source carrying it can enter the profile id
  (the one place a Brave-style code earns its keep). Two people who both type
  "User 1" on different sources do not merge by accident — the ids differ.
- **Not private.** Anyone who can open the share can read or edit any
  profile's files. That is fine for a household and must be said in the UI
  and the docs. Encrypting a profile with a passphrase is possible later; it
  needs a crypto dependency and a "forgot the passphrase" story, so not now.

### 5.1 What the user sees — almost nothing

The engine is background machinery, not a feature. The whole surface:

- **Who's watching?** — only once a source carries a second profile: a list
  of the names found on the source, pick one. Nothing to remember; typing a
  name (or a profile code) is only for a device that shares no source with
  the profile yet.
- **The OS's own permission prompts** — Local Network on macOS and iOS, the
  firewall on Windows — when a device first reaches the source over the
  network. Asked by the OS, once.
- **One switch per folder** to keep the store out of it (§2).
- **Settings › Devices** — devices seen, each one's last write, "Forget this
  device" (§7.7). Not for daily use: it is where "my progress didn't show up"
  gets answered, because a sync that fails silently is the worst failure this
  design can have.

No sync button, no conflict dialog, no status in the header. A merge never
asks: rows merge by the rules in §3, and nothing is ever deleted by a merge
(only by Forget).

## 6. Mobile clients

- Talk only to a source over the network (WebDAV or plain HTTP — the player
  opens HTTP URLs on both platforms; a WebDAV listing is plain HTTP through
  the `http` package already in the stack).
- Download copies into the app's own storage (no SMB client, no Files
  bookmarks, no Android content URIs to fight), play them locally.
- Keep the next K unwatched episodes of each show being watched; delete a
  watched copy N days after it was watched; delete only copies the app
  downloaded; let one be kept. The N-day grace also covers a mistaken
  "mark watched".
- Read the library facts and the profile from the source's `.anilocal/`;
  write their own profile file back.
- No Fetch on a phone.

## 7. Holes

Each hole, why it is real, and the best answer found so far. Unanswered ones
say so.

### 7.1 Watch state lives per source, but a show spans sources

Episodes 1–12 on the NAS, 13–24 on the Mac drive. A phone that sees only the
NAS reads "furthest watched: 12" and offers episode 13 again — the next-up
rule (`episodeActionFor`) needs EVERY row for the show, not just the rows for
files on this source. And the space-limited viewer who deletes watched files
needs rows for files that no longer exist anywhere.

**Answer:** profile state is per SHOW, so a device writes a profile row to
EVERY writable, opted-in source that holds any of that show — or simply to
every opted-in source (rows are small; the merge drops duplicates). A source
that is read-only or offline at the time misses the row until the next write.
Cost: a library of 1,000 shows × a few hundred bytes per show per profile is
hundreds of KB per device per source. Measure before deciding.

### 7.2 Today's keys do not travel

Checked against schema v23:

- `series_id` is a **local surrogate**; for shows AniLocal has no AniList id
  for, each device mints its own (`series_identity.dart`). Two devices name
  the same show differently.
- `library_folders.path` and every `folder_path` are **absolute**
  (`/Volumes/Anime` here, `\\nas\anime` on Windows, nothing like either on a
  phone).
- `match_overrides` is keyed by **size + modification time**, and
  filesystems keep modification time at different precision (FAT: 2 s).

**Answer:** the shared format never uses a local key. Shows are named by
their external ids (AniList, Kitsu, MAL, AniDB — the `series_external_ids`
set; two devices agree on a show when any id matches). Files are named by
path RELATIVE to the library folder, plus size. The local cache keeps its own
keys and maps on read. This is the "portable identity" slice (§9) and it is
worth doing even without sharing: a moved folder, a renamed drive and a
second computer are the same problem.

### 7.3 Which folder is "the library"?

The Mac adds `/Volumes/Anime`; a Windows box adds `\\nas\anime\Shows`, a
SUBFOLDER of the same share. Their `.anilocal/` folders are in different
places and they never see each other.

**Answer (partial):** look upward for the nearest ancestor `.anilocal/`, the
way git finds `.git` — but reading parents of a network path can be denied,
and stopping is ambiguous. Alternative: the store's location is chosen
explicitly when opting in ("this share's store is at its root"). Unresolved.

### 7.4 Automatic identification is not shared, so devices can disagree

Only fix-matches were going to be shared. But two clients can identify the
same un-corrected file differently — a different metadata source order, an
older parser (the bare-number fix of 2026-12-03 changed results), AniList
answering differently on two days. Then the Mac's watch rows land on show A
and Windows' on show B, and progress silently splits.

**Answer:** identity itself is a library fact. The first device to identify
a file writes the result (external ids + anchored episode) to its library
file; other devices ADOPT a result already there instead of identifying
again. A device whose parser would now answer differently does not overwrite
the shared answer — it can flag the disagreement for the user. Cost: this is
a second identification path ("adopt from the source") next to the existing
one, behind the same `lib/data/scanner` seam.

### 7.5 Episode numbering differs between devices

Watch rows are keyed by the ANCHORED episode, and anchoring depends on the
provider's episode count and the continuous-numbering setting (the Urusei
Yatsura 196+ case). Two devices with different metadata anchor the same file
to different numbers.

**Answer:** the shared identity (§7.4) carries the anchored number, so the
number travels with the file instead of being recomputed. Display numbering
(continuous or not) stays a per-device or per-profile choice on top of it.

### 7.6 Clocks lie

Latest change wins only if clocks agree. A phone a week offline whose clock
is fine still wins wrongly: its resume point from a week ago is "newer" than
nothing — fine — but a device with its clock an hour fast wins every
conflict for an hour.

**Answer (partial):** watched is nearly monotonic — merge it as "watched
wins, unless a manual unwatch is newer"; resume points are low stakes. A
hybrid logical clock per device would bound skew; probably not worth it
before measuring how often it bites.

### 7.7 Dead devices pile up

Every install gets a device id; a reinstall or a sold phone leaves a file no
device will ever update again. It is still authoritative for its last rows
(correct — that is the watch history), but files accumulate and every scan
reads them all.

**Answer:** "Forget this device" folds the dead device's rows into the
current device's own file, then deletes the dead one — the single, explicit
exception to one-writer-per-file, safe only because the user says the device
is gone.

### 7.8 Opt-in and the read-only source

A read-only share (permissions, a borrowed drive, a user who does not want
app files among their media) cannot hold the store. That user gets today's
behaviour on that device and nothing shared — correct, but it means two
devices on a read-only source never agree on anything. A
"store somewhere else" option (a writable folder that holds the store for a
read-only source) fixes that at the price of a second location to keep
track of. Unresolved; probably not needed early.

### 7.9 Source pins are taste as much as fact

Pinning the BD copy over the TV copy is a preference. Kept per library in §4
for simplicity; moving it per profile later means a migration. Decide before
building, not after.

### 7.10 The UI must never wait on the source

`CLAUDE.md`'s rule: the read path is the local cache. A sleeping NAS spinning
up its disks on launch would break it.

**Answer:** the store is read on the FILL path only (scan, refresh), into the
local cache. Writes go to a local outbox and flush when the source is
reachable — the folder-health monitor's reconnect event is the trigger it
already emits.

### 7.11 Our own folder, in someone's media

`.anilocal/` must be skipped by our scanner and by Fetch's arrival diff, set
hidden on Windows (a leading dot hides nothing there), and must not confuse
other media servers sharing the folder (Plex and Jellyfin skip dot-folders;
unmeasured for others).

### 7.12 The store is untrusted input

Anyone with write access to the share can write any file in `.anilocal/`. So:

- every file is parsed defensively (size caps, schema validation, bad rows
  dropped, never a crash);
- **nothing that leads to running code is ever read from the store** — no
  script path, no approval hash, no fence rule. If the Fetch settings synced,
  anyone able to write to the NAS would get code execution on every device
  that trusts it. App settings stay local, full stop.

### 7.13 A phone over plain HTTP cannot write back

§6 has the phone write its profile file to the source. A read-only HTTP
server cannot accept it. So a source used by phones needs WRITABLE WebDAV,
or the phone's progress never reaches anyone else. Worth saying in the setup
docs; unresolved whether a read-only mode (phone progress stays on the
phone) is acceptable.

### 7.14 Profiles brush against the out-of-scope list

`CLAUDE.md` rules out "multi-user accounts". A label with no authentication is
not an account, but the line must be written into `CLAUDE.md` or a later
session will flag the work as scope creep — and the line must stay: the
moment profiles grow passwords or permissions, they are accounts.

### 7.15 "A username to remember" is not a credential

On a shared folder, the share's own permissions decide who can write. If
devices ever talked to each other DIRECTLY over the LAN (§8, the mesh
paragraph), a profile name would become the only thing standing between
anyone on the Wi-Fi and a profile's history — and, worse, the library facts
every device adopts (§7.4). A name is guessable; "User 1" is guessed first.

**Answer:** keep the mailbox design (no listening device, so the share's
permissions remain the gate). If direct exchange is ever built, a device
joins by being APPROVED on a device already in the profile ("Allow Pixel to
join User 1?") — one tap, still nothing to remember — and peers then trust
each other by a key exchanged at that moment, never by the name. That is
also when the no-server rule would need rewording: a listener in a running
app is not a bundled server, but `CLAUDE.md` says "no daemon" and the line
must be redrawn deliberately, not drifted across.

### 7.16 Size

This is a sync engine: a format, a merge, per-device files, identity
adoption, a profile layer, an outbox. It is not a slice; it is a program of
several, and the touch UI for phones is another on top. Rejected cheaper
alternatives, for the record: syncing the local SQLite file with a file-sync
tool (corrupts — §3); a Mac app that serves the phones (a server, and the Mac
must be awake); each device identifying on its own and sharing only
fix-matches (§7.4).

## 8. Where the engine sits, and what else it is for

**It is the replication of seam #5.** The data the store carries is exactly
the set `CLAUDE.md` already calls sacred — fix-matches, source pins, watch
state, hidden episodes, show preferences: the tables the fill path has no
write path to, written only by user actions through the repository. That
write path is the one choke point to hook: a user action writes the local
row as today AND queues it for the store; the fill path reads the store into
the local cache. Shape, keeping the seams:

- `lib/domain`: the interface (what a store can hold, the merge rule — plain
  Dart, unit-testable without a disk).
- `lib/data/<store module>`: the file format on a folder, the outbox, the
  atomic writes.
- The scan pipeline (`lib/sync`) reads it; `lib/ui` never sees it.

**Name it anything but "sync".** `lib/sync` is the scan pipeline
(`LibrarySync`), and "sync" was retired from the UI because users could not
tell Scan from Refresh metadata. A third meaning would undo that.

**Other uses, best first:**

1. **Backup and restore.** Today, resetting the data folder or losing the Mac
   loses every fix-match and the whole watch history. The same format,
   written by one device to any folder (a USB stick, the NAS), is a backup;
   reading it back is a restore; reading it on a new computer is a move. No
   merge needed — one writer, one reader.
2. **A second device that needs no network.** Identity adoption (§7.4) means a
   new desktop pointed at an opted-in source shows the library already
   identified, before AniList answers anything.
3. **Shared caches, maybe.** Metadata, art and skip answers could be adopted
   from the store instead of fetched again. They are regenerable, art is
   large, and the cache is a projection by rule — so this is an optimisation
   to measure, not a goal.

**Not for:** app settings and anything Fetch (§7.12); live playback state
across devices (watch-together is out of scope); anything real-time.

**A mesh, not a hub — in the data, not the network.** The source is not an
authority over the decisions: it is a mailbox. Every device writes only its
own files and computes the same merged answer from all of them, so the DATA
model is already peer-to-peer. What is not built is devices talking to each
other directly, on purpose: every device would become a listening server
(the no-server rule; firewall prompts on macOS and Windows), phones are
rarely awake at the same time as the desktop (so a mesh needs
store-and-forward anyway — which is what the folder already is), peers need
pairing and encryption, and reaching a device away from home needs a relay
service. Because the format is one writer per file, a folder **replicated by
a peer-to-peer file-sync tool the user already runs** (Syncthing and the
like) carries it without a single conflict — a mesh for whoever wants one,
with no networking code in AniLocal. Say so in the docs as "works with",
never as a dependency. Revisit direct peer exchange only if a measured need
appears that a replicated folder cannot meet.

**Does it make AniLocal more local?** Yes, in the sense that matters: today
the user's decisions live in one app's private SQLite file on one machine.
With the store they live in the user's OWN storage, in a plain documented
format, beside the files they describe — surviving a reinstall, a reset, a
new computer, and readable by any client including one we never write. That
is "local-first" in the full sense (data on devices and storage the user
owns; no service in the middle). The condition: it syncs through storage the
user already has and never through a service, and a single-device user who
never opts a folder in has nothing new to manage.

## 9. Order, if this goes ahead

1. **Decide:** a `ROADMAP.md` entry and the scope line in `CLAUDE.md` (§7.14);
   the open choices in §7.3, §7.8, §7.9 and §7.13.
2. **Portable identity** (§7.2) — local only, no behaviour change, useful on
   its own: every piece of user data gets a source-relative, external-id
   form; a moved or renamed folder keeps its fix-matches and pins.
3. **Backup and restore** (§8, use 1) — the store format with one writer and no
   merge: export the sacred data to a folder, import it back. Useful on day
   one, and it fixes the format before anything depends on merging it.
4. **Measure** scans over the network against a real NAS (a full scan and a
   no-change rescan), and the store size from §7.1.
5. **The store, desktop to desktop**: library facts + identity adoption,
   then profiles. Mac and Windows over one NAS prove the format with full
   tooling before any phone exists.
6. **A phone client** as one more reader and writer of a proven format:
   manifest → one download → playback → profile write-back → keep/delete
   rules → touch UI.
