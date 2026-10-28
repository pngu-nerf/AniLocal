# Media-player regression checklist

Walk this against the running player after any restyle of the theater/player
screen. Every item is **behavior that must survive a visual reskin** — same
behavior, new styling. Grounded in the code as of the VFD player-finish pass.

> **Picture quality is sacred:** video and cover art render pristine — no
> effects/tint/scanlines on the *content*; any "screen" treatment lives only in
> chrome/bezels *around* it.

## A. Screen shell & chrome
- [ ] Theater opens from the detail page; shows video + series-info + episode rail (`theater_screen.dart`).
- [ ] **The player uses the ONE hoisted header** — it builds no header of its own. Exactly one header widget is on screen entering and leaving the player, with no second bar spawning in or sliding away.
- [ ] **No window frame anywhere** — every screen is edge-to-edge on the chassis: no blue border, no rounded-top clip, no inset. Entering/leaving the player must therefore produce NO horizontal shift (there is no frame-width delta left to cause one). Content is clipped by the macOS window's own rounded corners.
- [ ] **Fullscreen hides the header everywhere** (not just in the player), driven straight from the window's fullscreen signal.
- [ ] **Fullscreen only ENGAGES in the player.** On the library/detail/Unmatched/Fix-match pages the green button and `Cmd-Ctrl-F` must NOT go fullscreen — they zoom the window instead, traffic lights intact. Entering fullscreen there would hide the header AND the traffic lights, leaving no way out.
- [ ] **Escape always exits fullscreen, from any page** — the app-wide backstop, not the player's shortcut. Verify it works with nothing focused. Escape must NOT be swallowed when not fullscreen. (Suspected: a dialog over a fullscreen theater loses its Escape to the backstop — UNREPRODUCED, so the backstop is deliberately unchanged; reproduce "fullscreen, nothing focused, dialog open, Escape" before narrowing it.)
- [ ] **Leaving the player while fullscreen exits fullscreen** (the runner force-exits when the player withdraws permission), so a popped player can't strand the window.
- [ ] **Toggling fullscreen mid-playback does not restart playback** — no blink, no resume jump, no post-toggle shift. The header slot collapses to zero height rather than being removed, so the Navigator (and `VideoZone` inside it) is never re-parented. This is the acceptance criterion for the player joining the shared header.
- [ ] Back button clears the macOS traffic lights and pops back to detail.
- [ ] Header title reflects the series (english→romaji→native→fallback).
- [ ] Video "stage" background stays true/near-black behind letterboxing — reads as theater, not a gap.

## B. Visible elements
**Video zone** (`video_zone.dart`, behaviour in `playback_session.dart`)
- [ ] Video renders via media_kit `Video` — **no tint/effect/overlay on the texture**.
- [ ] **A file that cannot be opened says so** — "Couldn't play this episode" with mpv's line under it, centred over the frame; the line is also in Copy diagnostics. Never a silent black frame. A drive unplugged mid-playback lands here too, and Back still works.
- [ ] **Anything pushed over the player pauses it, and its going away resumes it** — Settings, a dialog, Licences. Resume happens only if it was PLAYING when covered (`pauseForObscured` / `resumeIfObscurePaused`); a viewer who had paused stays paused. The header is intact after.
- [ ] **⚙ › Sources** lists an episode's sources (`folder › file`) for a show in several folders, with Automatic; choosing one re-opens the same episode on that file at the SAME position (even if the episode is marked watched) and pins it — the same pin the show page's "Choose source…" writes. Absent for a single-source episode.
- [ ] Controls overlay drawn by media_kit's `Video(controls:)` builder (same builder windowed **and** fullscreen).

**Series-info zone** (`series_info_zone.dart`)
- [ ] "NOW PLAYING" eyebrow + episode title, cover art, series title, native title, meta line; sized to content (no scroll, no dead whitespace).

**Episode rail** (`episode_list_zone.dart`)
- [ ] "EPISODES" eyebrow + count; rows with number chip, title, resume-progress bar.
- [ ] Now-playing row highlighted (fill + accent left border).
- [ ] Empty-episode state renders ("No episodes here yet.") — only for a show with NO episodes. **While the list is still loading the rail shows a spinner, never the empty copy** (information fails neutral). The info zone likewise shows no episode count until it knows one.

**Control bar + every control** (`player_control_bar.dart`, `player_controls.dart`, `vfd_control.dart`)
- [ ] **The bar is ONE VFD display**: a solid true-black panel edge-to-edge (top bezel hairline), phosphor glyphs and dot-matrix legends throughout — no bone-white Material icons, no chassis keys, no gradient ramp. Styling lives in `vfd_control.dart` only; meter cells in `segmented_meter.dart` only.
- [ ] **Lit/unlit state language** — the transport etches BOTH ▶ and ‖ and lights the one that is TRUE (playing → ▶ lit, ‖ dark at the same level an unlit meter cell uses); the tooltip still names the action. Hovering BRIGHTENS the phosphor; there is no grey Material ripple anywhere on the panel.
- [ ] Play/Pause (tap toggles playback regardless of which legend is lit) · Seek bar · Time readout (`m:ss / m:ss`, dropped when compact `<520`).
- [ ] **Centred EP readout** — "EP 12" in dot matrix, present in BOTH modes (one shared config); a special/extra (position ≤ 0) reads "SPECIAL" rather than "EP 0"; dropped when compact `<520`.
- [ ] **Volume is a segmented meter, not a slider** — the SEEK BAR's cells exactly (shared painter: same 3/1.5 pitch, lit + bloom, faint unlit ahead, brighter peak cell at the level). Click anywhere sets it; drag sets live; mute reads as a meter with nothing lit. Folds to the mute glyph alone when compact `<520`.
- [ ] Volume mute glyph toggles 0↔100 · Subtitles popup (Off/Auto/tracks, current checked); the CC legend is LIT while a track is showing and dark when subtitles are off.
- [ ] Settings → Playback-speed submenu (0.5–2.0, current checked) · Fullscreen toggle (rightmost).
- [ ] Skip Intro / Skip Outro transient buttons (above the timeline, lit segment frames) · Up-next control (transient: lit "PLAY NEXT ns" segment + glyph cancel; next title in the tooltip).
- [ ] Right slot order volume → subtitles → settings → fullscreen; adapts at `<520` without overflow.

**Seek bar** (`seek_bar.dart`)
- [ ] Segmented meter; lit up to play position, unlit ahead; playhead cursor (widens while scrubbing).
- [ ] Intro/outro skip regions shaded on the real timeline, clamped to `[0,1]` (overhang never draws past the bar); missing window → nothing.
- [ ] `skipSpanFraction` unit tests still pass.

## C. Interactions
- [ ] Play/Pause button toggles playback.
- [ ] Click empty video area toggles play/pause **and** reveals the bar.
- [ ] Seek bar: tap-to-seek and drag-to-scrub both seek; scrubbing shows the dragged position.
- [ ] Volume meter: click-to-set and drag-to-set both change volume live; mute glyph toggles 0↔100 and the meter empties/fills to match.
- [ ] Subtitles selection switches track; Settings→speed changes rate.
- [ ] Skip Intro/Outro seek (intro→window end; outro→credits end, clamped to file end — never advances).
- [ ] Up next: "Play now" advances immediately; "Cancel" dismisses.
- [ ] Keyboard: `space` play/pause · `←/→` seek ∓10s · `↑/↓` volume ±5 · `Esc` exits fullscreen only. **`→` past the end advances to the next episode** (not a clamp).
- [ ] Mouse move over video reveals controls + cursor.
- [ ] Controls auto-hide after 3s idle **only while playing**; paused keeps them.
- [ ] Cursor hides with the controls (idle while playing), returns on movement.
- [ ] Episode rail tap swaps the video in place (no navigation); same-episode tap is a no-op.
- [ ] Rail resize divider: drag resizes (video reflows); invisible at rest, accent on hover/drag; resize cursor; clamps 0.18–0.45; persists on drag end.

## D. Fragile / invisible behavior — verify explicitly
- [ ] **Focus ownership** (`player_control_bar.dart` `_focus`, in `_PlayerControlsState`): shortcuts keep working after clicking a control, hovering back over the video, tapping an episode, and returning from fullscreen (reclaimed on `onEnter`/`onPointerDown`).
- [ ] **Bar never holds keyboard focus** (`Focus(canRequestFocus:false, descendantsAreFocusable:false)` around the bar): a focused slider/button must not swallow space/←/→.
- [ ] **Rail can't steal focus** (`InkWell canRequestFocus:false`, episode tile).
- [ ] **Fullscreen enter/exit** works via ⛶ and `Esc`, both through the ONE `PlayerControlsActions.toggleFullscreen`; same bar/config both modes. **No route is pushed** — the theater's own state hides the chrome and the OS window is toggled directly.
- [ ] **Toggling fullscreen does NOT interrupt playback** (no black flash, no resume jump): the layout is shape-invariant, so the video zone is repositioned, never rebuilt.
- [ ] **The transition is INSTANT and reads as ONE motion** both ways — no freeze-frame, no catch-up jump, and no visible "window first, then layout" step. Fullscreen is BORDERLESS (`MainFlutterWindow.setBorderlessFullscreen`: resize to the screen + hide menu bar/Dock), deliberately NOT a macOS fullscreen Space — the Space transition is a fixed ~400ms system animation that separates the two changes. Reintroducing `toggleFullScreen`'s native path brings the two-step back.
- [ ] **Menu bar + Dock hide on enter and come BACK on exit** (the exit restores the saved presentation options, not a hardcoded empty set).
- [ ] **Traffic lights hide in fullscreen** and return on exit — they float over our content, so unlike native fullscreen nothing hides them for us.
- [ ] **No shadow in fullscreen**, restored on exit. **ROUNDED CORNERS IN FULLSCREEN ARE EXPECTED** — a known, accepted cosmetic limitation, NOT a defect to report. The corner-squaring call in `MainFlutterWindow.swift` is a documented no-op on current macOS; squaring them for real needs either `styleMask = .borderless` (kills keyboard + cursor input — the regression below, which bit twice) or oversizing the window past the screen (crops video + control bar). Rounded corners are the deliberate lesser evil. Do not "fix" this with `.borderless`.
- [ ] **KEYBOARD WORKS ON THE FIRST PRESS IN FULLSCREEN** — enter fullscreen and press `Esc` (or space/arrows) WITHOUT clicking first. A swallowed first press means the window lost key status. Repeat offender: verify explicitly every time the native window code changes.
- [ ] **CURSOR WAKES ON WIGGLE IN FULLSCREEN** — let the cursor hide (3s idle while playing), then move the mouse WITHOUT clicking. It must reappear. This dies from the same root as the item above (no key status → no `mouseMoved` → `Listener.onPointerHover` never fires), and separately from rewiring the wake onto the `MouseRegion`.
- [ ] **`Cmd-Ctrl-F` toggles OUR fullscreen**, identically to ⛶ — the runner overrides `toggleFullScreen(_:)` so the system shortcut (and View ▸ Enter Full Screen) can't drop the window into a native Space behind our back.
- [ ] **Exit restores the exact previous window size + position.**
- [ ] **The green traffic light ZOOMS** (does not exit fullscreen) — expected borderless behaviour; exit is ⛶ / Escape.
- [ ] **Overflow-crash guard** (`theater_layout.dart` `LayoutBuilder` clamps a transient unbounded width/height during the fullscreen-exit pop; series-info `ConstrainedBox(maxHeight)`). Don't remove; don't size the video by a fraction-multiply that could go infinite.
- [ ] **Red-screen-crash guard** — now STRUCTURAL: fullscreen pushes no route, so nothing can outlive a route-scoped inherited widget. Never reintroduce media_kit's `toggleFullscreen(context)` / `enterFullscreen` (that route is the crash's precondition).
- [ ] **Tooltip guard is TWO hooks** — the root-navigator observer AND `TooltipDismissOnResize` (window metrics), plus a synchronous dismiss inside the toggle. Deleting the resize hook brings back the `size == theater.size` crash, because fullscreen no longer produces a route transition.
- [ ] **Hit-test / pointer routing**: click-to-pause `GestureDetector(opaque)` is the **bottom** Stack child; control bar above it; hidden controls wrapped in `IgnorePointer`.
- [ ] **Wake-on-move on `Listener.onPointerHover`, not the MouseRegion** (a `MouseRegion` with `cursor:none` stops firing its own `onHover`).
- [ ] **Cursor-hide scoped to the video overlay only** — the rail and series-info keep their cursors.
- [ ] **Media-remote** (AirPods/media keys/Bluetooth) route to the same `play`/`pause`/`playOrPause`/next paths; `updateNowPlaying` current; `dispose()` relinquishes.
- [ ] **Auto-skip** (off/button/auto; auto seeks once per window; outro seeks within the episode — landing 750ms short of the end, so the seek itself can never complete the episode; outro button hidden during the up-next pre-roll). In **off**, the timeline shades no markers either.
- [ ] **Resume point survives a rail tap in auto mode** with an intro at 0:00 — the position-zero event `open()` reports before the resume seek must not fire the skip (`PlaybackSession._awaitingStart`; pinned by `playback_session_test`).
- [ ] **Settings changed over the player apply to the PLAYING episode** — change skip mode / auto-play / threshold from the player's ⚙, close, and the current episode behaves accordingly (`VideoZone.settingsRevision`).
- [ ] **Confidence gate** — a **conflicting** window (two sources whose windows overlap less than `kSkipCorroborationMinOverlap` = 60%, judged on read when cross-checking is on) still shows its Skip button but **never fires on its own**, in auto mode. Skipping into real content is what a viewer cannot undo; an unoffered skip is a keypress. Corroborated and single windows auto-skip normally.
- [ ] **Minimum skip length** — with Settings › Playback › "Ignore skips shorter than" set, a window below the floor shows **no button, no marker, no auto-skip**, consistently in the player, the timeline strip and the detail page (it is filtered on the READ path, so no rescan is needed and the change is immediate).
- [ ] **Up-next / auto-advance** (pre-roll last ~5s, countdown, cancelable; completion advances when enabled & not cancelled; season boundary stops cleanly; single `advanceToNext()`, which joins an advance already in flight — the countdown, the completion event, a media-remote "next" and a held → cannot open the same episode twice or skip one). **Holding → at the end advances ONCE**: key repeats are swallowed at the end, not turned into advances.
- [ ] **Resume position** (`open(startAt: resumePosition)`; persists on a 1s tick ONLY when the position moved, on pause, 250ms after a paused scrub settles, on episode switch / dispose / app-inactive; skips saving once watched or at zero; watched once within the watched-threshold of the end — default 90s, Settings → Playback). **A manually-unwatched episode is re-marked watched by playback** crossing the threshold (the pin dissolves; `watch_state_test`). **A saved position within 5 s of the end starts the episode over** (`hasResumePoint`; `playback_resume_start_test`) and shows no resume line.
- [ ] **Swap-in-place** (`ValueKey(widget.series.seriesId)`, in `theater_screen.dart`) — episodes swap on the same controller; a different series gets a fresh frame.
- [ ] **Bar surface fades WITH the controls** — the solid VFD panel is inside the same `AnimatedOpacity` (200ms) + `IgnorePointer` as the bar, so idle-while-playing clears panel *and* controls and the picture is left pristine. It must never become a permanent strip over the video.

- [ ] **Cmd-Q commits the position, awaited.** Seek to a distinctive time, quit at once, relaunch → Continue watching shows that time. The runner asks Dart before terminating (`applicationShouldTerminate` → the quit hooks); the 1-second save timer and the `onInactive` save are no longer the only writers.
- [ ] **A placeholder played mid-scan keeps its progress** once the scan identifies it — the save resolves the real series by file at write time.
- [ ] **An error clears on PLAYBACK, not on a position report**: two consecutive forward steps of at most `kPlaybackStepMax` (2 s). A seek on a dead stream reports its target and a stuck stream re-reports its position; neither clears the notice (it used to flicker). The error block sits in an OPAQUE `XpPanel(inset: true)` well — the show page's error-state panel — so it is one look over black (failed open) and over a frozen frame (stall). Never a translucent or rounded card: nothing in the instrument is, and a translucent one read as two different error screens.
- [ ] **A dead stream has THREE signals, and each is handled**: an engine error at position 0 (a failed OPEN), a `completed` far from the end (a truncated read), and a **stall** — the position frozen for `kStallTolerance` (6 s) while the engine says it is playing, with the file probed and found gone (a volume that vanishes mid-read makes mpv emit nothing at all). A stall with the file still present is buffering and is left alone. Pause is never a stall.
- [ ] **Nothing advances without playback, and nothing advances from a dead stream.** A `completed` from a file that never played (0-byte, a vanished drive → EOF at 0) is a FAILED OPEN; a `completed` farther than `kCompletionTolerance` (5 s) from the duration is a stream that DIED (a drive pulled mid-play makes mpv report EOF where its buffer ran dry). Neither advances: an Automatic episode falls through to another source at that position, otherwise the error shows with Retry. Only a completion at the end advances.
- [ ] **A failed open on an Automatic episode falls through** to the next source at the same position, with *Playing the source in <folder> instead* over the frame for a few seconds; each source tried once. A PINNED episode is never switched — it shows the error.
- [ ] **The error notice has Retry**, which re-reads the CURRENT episode (the one an advance may have moved to — `advance()` updates `_origin`) and re-opens it where it was, with every source fair again and the rail told. An error mid-play is cleared by the next progress event. A source picked after a corrupted one keeps the place (`_lastPos` when the failed open left `_position` at zero).

## E. States
- [ ] **Playing** — controls auto-hide after 3s; cursor hides with them.
- [ ] **Paused** — controls + cursor stay (no auto-hide).
- [ ] **Controls visible vs hidden** — fade (panel included); hidden = non-interactive + cursor none.
- [ ] **Windowed vs fullscreen** — identical control set/behavior; enter/exit clean (no overflow, no red screen); shortcuts + skip buttons work in both.
- [ ] **Loading** — rail empty until episodes load; video opens at resume position.
- [ ] **Up-next countdown** — "Up next: … · Ns", Cancel/Play-now; outro skip suppressed during it.
- [ ] **Skip-available** — Skip Intro/Outro appear only within cached windows (button mode); nothing when no cached data or `SkipMode.off`.
- [ ] **Season boundary** — no next episode: pre-roll doesn't advance; playback stops cleanly.
