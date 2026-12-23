import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/fetch_runner.dart';
import '../../domain/fetch_script.dart';
import '../../domain/models/fetch_outcome.dart';
import '../../domain/models/fetch_report.dart';
import '../../domain/models/fetch_request.dart';
import '../../domain/models/fetch_settings.dart';
import '../../domain/models/fetch_state.dart';
import '../../domain/models/series.dart';
import '../../domain/paths.dart';
import '../library_services.dart';
import '../routes.dart';
import '../widgets/notices.dart';
import 'fetch_interruption_dialog.dart';
import 'fetch_report_dialog.dart';

/// Fetch ONE episode of ONE show: the whole flow behind every Fetch button
/// (the card's strip, the ghost tile, the show page's header), in one place.
///
/// 1. Read the Fetch settings; nothing set → say where to set it.
/// 2. RE-VERIFY the pin: inspect the script now and compare its hash with the
///    approved one. A changed file clears the approval and says so — the card
///    read `isReady` at its last reload, so this is the check that counts.
/// 3. Build the facts (titles, ids, destination, the show's folder inside it,
///    the files present) and run, through `FetchControl` (one at a time, never
///    during a scan). Watch the destination's drive meanwhile: a disconnect
///    cancels the run and asks Retry/Stop.
/// 4. Show the report. "Scan and close" runs the page's own Scan.
Future<void> fetchEpisode(
  BuildContext context,
  LibraryServices services, {
  required Series series,
  required int episode,
  required HeaderHooks header,
}) async {
  final fetch = services.fetch;
  final ready = await _approvedScript(context, services);
  if (ready == null) return;
  final (:runner, :settings, :path, :approved, :destination, :manifest) = ready;

  final episodes = await services.repository.episodesFor(series.seriesId);
  // Every copy of every episode: the active file and each source's file.
  final files = <String>{
    for (final e in episodes) ...[
      if (e.fileRef.isNotEmpty) e.fileRef,
      for (final s in e.sources) s.fileRef,
    ],
  }.toList();
  final request = FetchRequest(
    series: series,
    episode: episode,
    destination: destination,
    scriptPath: path,
    scriptHome: await runner.scriptHomeFor(approved),
    showDirectory: showDirectoryIn(destination, files),
    filesPresent: files,
    fenceRules: settings.allowList,
    fenceEnabled: settings.fenceEnabled,
    // Read from the file as it is NOW (the pin was just re-verified), so
    // nothing about it needs remembering.
    terminal: manifest.terminal,
  );

  if (!context.mounted) return;
  final run = await _runWatchingDestination(
    context,
    services,
    destination,
    () => fetch.start(request, seriesTitle: series.displayTitle),
  );
  if (run == null || !context.mounted) return;
  final (:outcome, :disconnected) = run;

  if (disconnected && outcome.cancelled) {
    final choice = await showFetchInterruption(
      context,
      FetchInterruption.destinationDisconnected,
    );
    if (choice == FetchInterruptionChoice.retry && context.mounted) {
      await fetchEpisode(
        context,
        services,
        series: series,
        episode: episode,
        header: header,
      );
    }
    return;
  }

  await _showReport(context, services, settings, header.onScan);
}

/// Run the Fetch script in SEARCH mode: the flow behind the header's Script
/// tab, on every page that has the header.
///
/// The same gate as [fetchEpisode] — settings, then the pin RE-VERIFIED
/// against the file as it is now — plus the one this mode adds: the approved
/// text must DECLARE the mode, or its facts (no show, no episode) would reach
/// a script that was never promised them. Then the script runs in a terminal
/// window through `FetchControl` (one library operation at a time), the
/// destination's drive is watched as for any fetch, and the same report
/// lists what arrived. [onScan] is the page's own Scan, for "Scan and close".
Future<void> searchWithScript(
  BuildContext context,
  LibraryServices services, {
  required Future<void> Function() onScan,
}) async {
  final fetch = services.fetch;
  final ready = await _approvedScript(context, services);
  if (ready == null) return;
  final (:runner, :settings, :path, :approved, :destination, :manifest) = ready;
  if (!manifest.searchMode || !runner.supportsTerminal) {
    // The tab read `searchReady` at the library's last reload; this is the
    // check that counts.
    fetch.searchReady.value = false;
    if (context.mounted) {
      showNotice(
        context,
        'This script does not declare search mode '
        '("# anilocal: mode search").',
        duration: kNoticeLong,
        problem: true,
      );
    }
    return;
  }

  final request = FetchRequest.search(
    destination: destination,
    scriptPath: path,
    scriptHome: await runner.scriptHomeFor(approved),
    fenceRules: settings.allowList,
    fenceEnabled: settings.fenceEnabled,
  );
  if (!context.mounted) return;
  final run = await _runWatchingDestination(
    context,
    services,
    destination,
    () => fetch.startSearch(request),
  );
  if (run == null || !context.mounted) return;

  if (run.disconnected && run.outcome.cancelled) {
    final choice = await showFetchInterruption(
      context,
      FetchInterruption.destinationDisconnected,
    );
    if (choice == FetchInterruptionChoice.retry && context.mounted) {
      await searchWithScript(context, services, onScan: onScan);
    }
    return;
  }
  await _showReport(context, services, settings, onScan);
}

/// Steps 1 and 2 of every script run: the Fetch settings, and the pin
/// re-verified against the script file as it is NOW. Null when the run must
/// not happen — the user has already been told why.
Future<
  ({
    FetchRunner runner,
    FetchSettings settings,
    String path,
    String approved,
    String destination,
    ScriptManifest manifest,
  })?
>
_approvedScript(BuildContext context, LibraryServices services) async {
  final runner = services.fetch.runner;
  if (runner == null) return null;

  final settings = await services.settings.loadFetchSettings();
  final path = settings.scriptPath;
  final approved = settings.approvedHash;
  final destination = settings.destination;
  if (!context.mounted) return null;
  if (path == null || approved == null || destination == null) {
    showNotice(
      context,
      'Set up a Fetch script in Settings › Scripts first.',
      duration: kNoticeMedium,
    );
    return null;
  }

  final ScriptManifest manifest;
  try {
    manifest = await runner.inspectScript(path);
  } catch (e) {
    if (context.mounted) {
      showFailure(context, "Couldn't read the fetch script.", e);
    }
    return null;
  }
  if (manifest.sha256 != approved) {
    // The pin is the protection: a swapped script never runs on an old yes.
    await services.settings.setFetchScript(path);
    services.fetch.searchReady.value = false;
    if (context.mounted) {
      showNotice(
        context,
        'The fetch script changed. Review it in Settings › Scripts.',
        duration: kNoticeLong,
        problem: true,
      );
    }
    return null;
  }
  return (
    runner: runner,
    settings: settings,
    path: path,
    approved: approved,
    destination: destination,
    manifest: manifest,
  );
}

/// Run [start] while watching [destination]'s drive: a disconnect cancels
/// the run and is reported back so the caller can ask Retry/Stop. Null when
/// the control refused (a scan or another fetch is running) — said already.
Future<({FetchOutcome outcome, bool disconnected})?> _runWatchingDestination(
  BuildContext context,
  LibraryServices services,
  String destination,
  Future<FetchOutcome> Function() start,
) async {
  var disconnected = false;
  final watch = services.folderChanges.listen((change) {
    if (change.isDisconnect && change.path == destination) {
      disconnected = true;
      services.fetch.cancel();
    }
  });
  try {
    return (outcome: await start(), disconnected: disconnected);
  } on FetchBlockedByScan catch (e) {
    if (context.mounted) showNotice(context, e.userMessage, problem: true);
    return null;
  } on FetchAlreadyRunning catch (e) {
    if (context.mounted) showNotice(context, e.userMessage, problem: true);
    return null;
  } finally {
    // Not awaited: the report must not wait on a stream's cancel (an empty
    // stream's cancel can resolve arbitrarily late), and nothing here needs
    // it to have finished.
    unawaited(watch.cancel());
  }
}

/// Step 4: the report of the run that just ended. "Scan and close" runs
/// [onScan], the page's own Scan.
Future<void> _showReport(
  BuildContext context,
  LibraryServices services,
  FetchSettings settings,
  Future<void> Function() onScan,
) async {
  final fetch = services.fetch;
  final report = fetch.lastRun.value;
  if (report == null) return;
  final scanNow = await showFetchReport(
    context,
    report,
    muteNonVideo: settings.muteNonVideo,
    openFile: services.playback.current?.fileRef,
    onDeleted: (deleted) => fetch.lastRun.value = _without(report, deleted),
  );
  if (scanNow && context.mounted) await onScan();
}

/// The show's existing folder inside [destination], when any of its [files]
/// lives there: the first path segment below the destination, or the
/// destination itself for a file sitting directly in it. Null when the show
/// has nothing there yet — the script decides where to put the first one.
String? showDirectoryIn(String destination, List<String> files) {
  for (final file in files) {
    if (!isUnderPath(file, destination)) continue;
    final rel = relativeTo(file, destination);
    final slash = rel.indexOf('/');
    return slash < 0 ? destination : '$destination/${rel.substring(0, slash)}';
  }
  return null;
}

FetchReport _without(FetchReport report, String path) => FetchReport(
  finishedAt: report.finishedAt,
  runs: [
    for (final r in report.runs)
      r.withOutcome(
        FetchOutcome(
          startedAt: r.outcome.startedAt,
          duration: r.outcome.duration,
          exitCode: r.outcome.exitCode,
          cancelled: r.outcome.cancelled,
          failure: r.outcome.failure,
          stdoutTail: r.outcome.stdoutTail,
          stderrTail: r.outcome.stderrTail,
          tailsPartial: r.outcome.tailsPartial,
          arrived: [
            for (final f in r.outcome.arrived)
              if (f.path != path) f,
          ],
          modified: r.outcome.modified,
          claimedFiles: r.outcome.claimedFiles,
        ),
      ),
  ],
);
