# The Fetch script contract (API 1)

AniLocal can press one button for you: **Fetch** the next episode of a show you are
watching. It does not know how. You write a small program — a shell script, a Python
file, anything your computer can run — and AniLocal runs it with the facts about the
episode. Where the file comes from is entirely your program's business: your NAS, your
archive, your own server. AniLocal passes facts, runs your program once per episode,
and then rescans the folder. Nothing in AniLocal names, ships or links a source, and
nothing fetches unless you press the button.

This page is the whole of what your script is told and what AniLocal expects back.

## What runs, and where

- The script is the file you chose in **Settings › Scripts**. On macOS and Linux it is
  executed directly, so it needs a `#!` line and the executable bit (`chmod +x`). On
  Windows a `.ps1` runs through PowerShell; other files run as themselves.
- AniLocal pins the script by its SHA-256. If the file changes, Fetch disappears until
  you review and approve it again.
- **Working directory:** the folder the script file is in.
- **Home:** each script gets its own folder under AniLocal's data folder,
  `scripts/<hash>/`. While it runs, `HOME` and `TMPDIR` point there (when that path is
  plain ASCII), so tools that honour them keep their caches and state out of your real
  home. Keep your own logs and state there too. **Reset library cache** sets this folder
  aside with the rest.
- One episode per run. A "fetch the whole season" is AniLocal calling your script once
  per episode, rescanning between runs. The one exception is **search mode** (below),
  which your script must opt into.

## What your script receives :)

### `facts.json` — the facts, as the first argument

The path to a JSON file is `$1`. Everything is in it, including anything that may not be
plain ASCII (titles, paths):

```json
{
  "api": 1,
  "mode": "episode",
  "dryRun": false,
  "episode": 4,
  "show": {
    "titles": { "romaji": "Kaguya-sama", "english": "Kaguya-sama: Love Is War", "native": "かぐや様は告らせたい" },
    "ids": { "anilist": 101921, "mal": 37999, "kitsu": null, "anidb": null },
    "format": "TV",
    "episodeCount": 12
  },
  "destination": "/Volumes/Local/anime",
  "showDirectory": "/Volumes/Local/anime/Kaguya-sama",
  "filesPresent": ["/Volumes/Local/anime/Kaguya-sama/Kaguya-sama - 01.mkv"],
  "scriptHome": "/Users/me/Library/Application Support/anilocal/scripts/3f2a9c…"
}
```

- `mode` is `"episode"` for everything on this page except search mode, where it is
  `"search"` and `show` and `episode` are null.
- `episode` is the AniList-numbered position within this show (season), not an absolute
  number across seasons. AniLocal does not know absolute offsets; your script does the
  mapping if your source needs it.
- `destination` is the library folder you chose for fetched files. Put the file there.
  `showDirectory` is the show's existing folder inside it, when there is one — a good
  place to drop the episode beside its siblings. It is null when the show has no files
  there yet; make a folder if you like.
- `filesPresent` lets you skip what is already there.
- `dryRun` is true for **Test run** in Settings: do everything except fetch, and say so.

### Environment variables — the ASCII mirror

For a one-line script these are handy. They carry only numbers and ids; titles and
paths are JSON-only, because an environment value that is not ASCII can fail to start
the process.

| Variable | Value |
|---|---|
| `ANILOCAL_FETCH_API` | `1` |
| `ANILOCAL_MODE` | `episode`, or `search` in search mode |
| `ANILOCAL_EPISODE` | the episode position (absent in search mode) |
| `ANILOCAL_EPISODE_COUNT` | the show's episode count, when known |
| `ANILOCAL_ID_ANILIST` / `_MAL` / `_KITSU` / `_ANIDB` | each id, when known |
| `ANILOCAL_DRY_RUN` | `1` or `0` |
| `HOME`, `TMPDIR` | your script's home folder (when ASCII) |

### Standard input

Closed. A script that waits for input will get end-of-file at once.

## What AniLocal expects back

- **Exit code 0** means done. Anything else is a failure and is shown with the last
  lines of what you printed.
- **Write the file completely, then rename it into place.** AniLocal lists the
  destination before and after the run, and a half-written file that lands under its
  final name would be reported as an arrival and could be scanned mid-write.
- **Block until the file is complete.** If your script hands off to a background
  downloader and exits, AniLocal sees nothing arrive and says so.

### Optional status lines

Print these on standard output, exactly in this form, and AniLocal shows them live.
Everything else you print goes into a short tail (the last 60 lines) shown in the
report — never into AniLocal's log.

| Line | Meaning |
|---|---|
| `anilocal: status <text>` | one line of what you are doing (cut at 120 characters) |
| `anilocal: progress <0–100>` | a percentage |
| `anilocal: file <path>` | a file you wrote — information for the report; AniLocal trusts its own listing |
| `anilocal: log <path>` | your own log file, for a Reveal button |

### Cancel

Cancel is offered wherever the fetch shows: the header's **Cancel** tab (every page), the
card's strip and the show page's button (press the Fetching button again), and Settings ›
Scripts.

Cancel sends `SIGTERM`, then `SIGKILL` five seconds later. Trap `TERM` to clean up a
partial file. Your script's own children (`scp`, `rsync`) are not signalled by
AniLocal — `exec` the transfer, or forward the signal in your trap.

## Search mode: a show you have none of

Everything above starts from a show already in your library. For one that is not there
yet, your script can offer **search mode**: the header gets a **Script** tab (left of
Scan), and pressing it runs your script in a terminal window, where it can ask you what
you want and fetch as many files as that takes.

Opt in with one header line, read with the declarations below and shown at approval:

```sh
#!/bin/sh
# anilocal: mode search
```

Without that line the tab is absent and your script is never run this way — a script
written for the per-episode contract would not expect what follows.

What is different in a search-mode run:

- **`facts.json`** has `"mode": "search"`, `"show": null`, `"episode": null`,
  `"showDirectory": null` and an empty `filesPresent`. `destination` and `scriptHome`
  are as always, and `reportFile` (null in a silent run) names the file described
  below. Branch on `mode` first.
- **Environment:** `ANILOCAL_MODE=search`; no `ANILOCAL_EPISODE`, no ids. The rest of
  the environment is your terminal's login environment, not AniLocal's — so your usual
  `PATH` applies.
- **A terminal, and a keyboard.** Standard input, output and error are the terminal
  window. Read from the keyboard; print whatever you like. Nothing you print reaches
  AniLocal — it is on screen already.
- **Your closing words go in a file.** Whatever you write to the file named by
  `reportFile` in the facts (also `ANILOCAL_REPORT_FILE`; it is in your script's home,
  which you can write) is shown in the report when the run ends — what you fetched,
  what you could not find, what to do next. It is read the way standard output is in an
  ordinary run: `anilocal: file <path>` and `anilocal: log <path>` lines are understood,
  everything else is shown as text, the last 60 lines. AniLocal empties it before each
  run; write it before you exit.
- **Any number of files.** Write each one completely, then rename it into place, as
  always. Name the folder after the show and give each file its title and episode
  (`<Title> - NN.mkv`): AniLocal identifies what arrived by name, at the next scan.
- **The fence still applies**, exactly as for a silent run. In particular a fenced
  script cannot open a browser or any other app. If the user has to visit a page,
  **print the URL** — it is clickable in the terminal.
- **Ending.** Exit 0 when done. Closing the window, or Ctrl-C, ends the run; so does the
  tab, which reads **Cancel** while the terminal is open (`SIGTERM` to your script and
  its children, `SIGKILL` five seconds later). Then AniLocal lists what arrived and
  offers a scan, as after any fetch.
- **The window afterwards.** After exit 0, or a Cancel from AniLocal, the window closes
  by itself. After any other exit code it stays, says so, and closes when Return is
  pressed — so an error can be read. Do not count on the window to say goodbye: that is
  what the report file is for. (Terminal and iTerm2; another terminal is left as it
  behaves.)

AniLocal opens the window by handing a small wrapper file (`terminal.command`, in your
script's home) to whichever app opens `.command` files — Terminal, unless you chose
another in Finder (Get Info › Open with › Change All). macOS only for now.

## Ordinary fetches in a terminal too

A per-episode fetch normally runs silently: no window, standard input closed. If your
script may need you — a prompt, a link to click, a password — add one header line:

```sh
#!/bin/sh
# anilocal: terminal
```

Every per-episode fetch (and the Test run) then opens a terminal window, exactly as
search mode does, and everything in "Search mode" about the terminal applies: the
keyboard, the terminal's own environment, the fence, Cancel, the window closing by
itself, and **`reportFile`** — which is then set for these runs too, and is the only way
your words reach the report. What you give up is the live part: `anilocal: status` and
`anilocal: progress` lines are not read while a terminal run is going (the card says
"Fetching…" and nothing more), because your output is in the window, not in a pipe.

The facts are the ordinary ones — `"mode": "episode"`, the show, the episode — and it is
still one episode per run. The two lines are independent: a script may declare
`terminal`, `mode search`, both, or neither.

## Declaring what you need (shown at approval)

The fence (below) lets your script see only the folders listed in Settings › Scripts.
Your script may **ask for** more in comment lines at the top, which AniLocal shows at
approval the way an app shows the permissions it requests:

```sh
#!/bin/sh
# anilocal: read /Volumes/NAS/anime
# anilocal: write /Users/me/Movies/incoming
```

Only the first 60 lines are read, only `# anilocal: read <path>`,
`# anilocal: write <path>`, `# anilocal: mode search` and `# anilocal: terminal`, and
reading stops at the first line that is code. These are
requests: the fence enforces the list the user approved, whatever the script says.

## The fence: what it is and is not

On macOS the script runs inside an OS restriction (the system sandbox profile
mechanism) that refuses file access outside the folders listed in Settings › Scripts.
By default that is: the destination and the script's home (read and write), your other
library folders and `~/.ssh` (read-only). You can add folders and turn the fence off.

What it guarantees: a write or read outside the list fails with "Operation not
permitted" before it happens, and AniLocal never looks at the content either way.

What it does not guarantee:

- **Network is open.** It is the point of a fetch script. A malicious script can still
  read what it is allowed to read and send it anywhere.
- **The per-user temp area is writable** (`/private/var/folders`), because tools need
  it. That area holds other apps' caches too.
- **Metadata is readable** everywhere: a script can see that a path exists.
- `HOME` pointing at the script's home is a convenience, not isolation. OpenSSH, for
  one, finds `~/.ssh` through the user database, which is why `~/.ssh` is in the default
  list. macOS's `mktemp` ignores `TMPDIR`.
- **Windows has no fence.** Linux's arrives with its port. The Settings row says which
  applies.

So the warning you see when approving a script stands regardless: it is unverified
third-party code that runs as you. Read it before you approve it.

## First connection to your NAS

With `~/.ssh` read-only, `ssh` cannot add a new host to `known_hosts`. Connect to the
NAS once from a terminal first, then AniLocal's runs will find the host already known.

## The one example in this repository: copy from a NAS over SSH

```sh
#!/bin/sh
# Fetch one episode from my NAS archive into the AniLocal destination.
# anilocal: read /Volumes/NAS/archive
set -eu

FACTS="$1"
EP="$ANILOCAL_EPISODE"
DEST=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["destination"])' "$FACTS")
SHOWDIR=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["showDirectory"] or d["destination"])' "$FACTS")
TITLE=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["show"]["titles"]["romaji"])' "$FACTS")

if [ "$ANILOCAL_DRY_RUN" = "1" ]; then
  echo "anilocal: status Would copy '$TITLE' episode $EP into $SHOWDIR"
  exit 0
fi

mkdir -p "$SHOWDIR"
echo "anilocal: status Copying episode $EP of $TITLE from the NAS"
NAME="$TITLE - $(printf '%02d' "$EP").mkv"
PART="$SHOWDIR/.$NAME.part"

# The archive keeps "<Title>/<Title> - NN.mkv"; adjust to yours. Run the
# transfer as a child so Cancel (SIGTERM) can be forwarded to it and the
# partial file removed.
scp -q "nas:/archive/$TITLE/$NAME" "$PART" &
CHILD=$!
trap 'kill -TERM "$CHILD" 2>/dev/null; rm -f "$PART"; exit 143' TERM INT
wait "$CHILD"

mv "$PART" "$SHOWDIR/$NAME"
echo "anilocal: file $SHOWDIR/$NAME"
```

Everything about where files live, how they are named and how the transfer happens is
in your script. AniLocal only passed the facts and pressed Go.
