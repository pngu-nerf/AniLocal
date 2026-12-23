import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../diagnostics/app_log.dart';
import '../../domain/fetch_arrivals.dart';
import '../../domain/fetch_cancellation.dart';
import '../../domain/fetch_protocol.dart';
import '../../domain/fetch_runner.dart';
import '../../domain/fetch_script.dart';
import '../../domain/models/fence_rule.dart';
import '../../domain/models/fetch_outcome.dart';
import '../../domain/models/fetch_request.dart';
import '../scanner/folder_scanner.dart';
import 'fence.dart';
import 'fetch_facts.dart';

/// The per-OS way to execute a script file, pure. macOS and Linux exec the
/// file itself (shebang + executable bit); Windows has neither, so the
/// extension decides the interpreter.
(String exe, List<String> args) scriptCommand(
  String os,
  String scriptPath,
  List<String> args,
) {
  if (os == 'windows') {
    final lower = scriptPath.toLowerCase();
    if (lower.endsWith('.ps1')) {
      return (
        'powershell',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptPath,
          ...args,
        ],
      );
    }
  }
  return (scriptPath, args);
}

/// Opens the wrapper at [wrapperPath] in a terminal window; false when it
/// could not. A seam so a test can run the wrapper without a terminal.
typedef TerminalOpener = Future<bool> Function(String wrapperPath);

/// macOS: hand the `.command` file to whichever app opens those — Terminal
/// unless the user chose another (Finder › Get Info › Open with). The app
/// names no terminal, the same way it names no source.
Future<bool> openInDefaultTerminal(String wrapperPath) async {
  try {
    final result = await Process.run('/usr/bin/open', [wrapperPath]);
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// [s] as ONE POSIX-shell word: single-quoted, with each embedded quote
/// closed, escaped and reopened. Nothing inside single quotes is expanded,
/// so a path or a fence profile passes through byte for byte.
String shQuote(String s) => "'${s.replaceAll("'", r"'\''")}'";

/// The `.command` file a search-mode run hands to the terminal, pure.
///
/// The script itself runs exactly as a silent run does — same command, same
/// fence, same working directory, same facts — but as the foreground job of
/// a terminal, so the user can type into it. The wrapper is the app's only
/// view of that session, through two files in the script's home:
///  - [pidPath], written first: the wrapper's pid, which in a terminal is
///    also its process GROUP (job control), so Cancel can signal the script.
///  - [exitPath], written last and renamed into place: the script's exit
///    code. Its appearance is "the run ended".
///
/// HUP, INT and TERM are caught and IGNORED by the wrapper (the script, in
/// the same foreground group, still gets them): a POSIX shell runs a trap
/// only when its foreground command returns, so the wrapper outlives a
/// closed window or a Ctrl-C just long enough to record how the script
/// ended — its real exit code, not one the wrapper made up.
///
/// THE WINDOW afterwards. A run that ended well (exit 0) or was cancelled
/// from the app (143, the TERM it sent) leaves nothing to read, so the
/// window goes at once. Any other ending stays on screen until Return is
/// pressed — the error is the one thing worth reading — and then goes too.
/// "Goes" is per terminal, which is why `TERM_PROGRAM` is read: iTerm2
/// closes a finished session by itself (measured); Terminal.app keeps
/// "[Process completed]" open by default, so there the wrapper leaves a
/// one-line AppleScript behind that closes the window on ITS tty once the
/// terminal's shell (this file's parent) has exited. It WAITS for that
/// exit rather than sleeping a fixed second: the shell saves its session
/// history on the way out, and a `close` that arrives while it is still
/// running makes Terminal ask "terminate running processes?" — seen
/// intermittently with the fixed delay. Measured on macOS 27: run from inside
/// Terminal it needs no Automation consent and raises no "terminate running
/// processes?" sheet. It must ignore HUP — the kernel hangs up the whole
/// foreground group when the session leader exits — and the wrapper must
/// itself exit 0, whatever the script did. Any other terminal is left as
/// it is.
String terminalWrapperScript({
  required String exe,
  required List<String> args,
  required String workingDirectory,
  required Map<String, String> environment,
  required String pidPath,
  required String exitPath,
}) {
  final tmp = shQuote('$exitPath.tmp');
  final b = StringBuffer()
    ..writeln('#!/bin/sh')
    ..writeln('# Written by AniLocal for ONE search-mode run of your Fetch')
    ..writeln('# script. Rewritten every time; deleting it is harmless.')
    ..writeln(r'ANILOCAL_TTY=$(tty 2>/dev/null) || ANILOCAL_TTY=')
    // The terminal's own shell, which runs this file and then exits.
    ..writeln(r'ANILOCAL_SHELL=$PPID')
    ..writeln('finish() {')
    ..writeln(
      "  printf '%s\\n' \"\$1\" > $tmp && mv -f $tmp ${shQuote(exitPath)}",
    )
    // Not a clean end and not the app's own Cancel: hold the window for the
    // error. Only on a real terminal — with no tty there is nobody to press
    // Return, and `read` would wait on a pipe for ever.
    ..writeln(r'  if [ "$1" != 0 ] && [ "$1" != 143 ] && [ -t 0 ]; then')
    ..writeln(
      "    printf '\\n[AniLocal] The script ended (exit %s). "
      "Press Return to close this window. ' \"\$1\"",
    )
    ..writeln('    read -r _')
    ..writeln('  fi')
    ..writeln(
      r'  if [ "$TERM_PROGRAM" = Apple_Terminal ] && [ -n "$ANILOCAL_TTY" ]; '
      'then',
    )
    ..writeln(
      r"""    ( trap '' HUP; n=0; while kill -0 "$ANILOCAL_SHELL" 2>/dev/null && [ "$n" -lt 100 ]; do sleep 0.2; n=$((n+1)); done; sleep 0.5; /usr/bin/osascript -e "tell application \"Terminal\" to close (every window whose tty of selected tab is \"$ANILOCAL_TTY\")" ) </dev/null >/dev/null 2>&1 &""",
    )
    ..writeln('  fi')
    // ALWAYS 0: the script's code is in the exit file, which is all the app
    // reads. Terminal.app refuses to close a window whose shell exited
    // uncleanly — the AppleScript `close` reports success and the window
    // stays (measured with 143) — so the wrapper itself always ends clean.
    ..writeln('  exit 0')
    ..writeln('}')
    ..writeln("trap ':' HUP INT TERM")
    ..writeln("printf '%s\\n' \"\$\$\" > ${shQuote(pidPath)}")
    ..writeln('cd ${shQuote(workingDirectory)} || finish 126');
  for (final MapEntry(:key, :value) in environment.entries) {
    b.writeln('export $key=${shQuote(value)}');
  }
  b
    ..writeln([exe, ...args].map(shQuote).join(' '))
    ..writeln('finish \$?');
  return b.toString();
}

/// Runs the user's Fetch script as a child process, inside the fence, and
/// reports what happened — never what the script was for.
///
/// Rules this class keeps, each learned the hard way or from the SDK docs:
///  - BOTH pipes are drained. A child blocks on a full pipe buffer, and
///    `exitCode` completing does not mean the streams are done.
///  - stdin is closed at once, so a script that prompts cannot hang.
///  - The environment is US-ASCII only ([fetchEnvironment]); every other
///    string is in `facts.json`, whose path goes in argv.
///  - After exit the streams are awaited with a short timeout: a grandchild
///    (`scp`) can hold them open; the tails are then marked partial.
///  - The fence profile is PRE-FLIGHTED, so a rejected profile is the app's
///    failure ("fence profile rejected"), never mistaken for the script's.
///  - Exactly one line reaches the app log per run: exit code and duration.
///    Nothing the script printed, and not its path, is logged — the failure
///    strings here are the app's own words.
///
/// A SEARCH-mode run ([FetchRequest.isSearch]) is the same command inside the
/// same fence, but started by a terminal rather than by this process, so the
/// user can type into it ([terminalWrapperScript]). The app then has no pipes
/// and no child: it watches two files the wrapper writes, checks the pid is
/// still alive, and signals the process group to cancel. Assumed, and stated
/// here because nothing enforces it: the terminal starts the wrapper within
/// [terminalStartGrace] and runs it as a job-control foreground job.
class ProcessFetchRunner implements FetchRunner {
  ProcessFetchRunner({
    required this.fence,
    required this.scriptsRoot,
    this.scanner = const FileSystemFolderScanner(),
    this.killGrace = const Duration(seconds: 5),
    this.drainGrace = const Duration(seconds: 2),
    this.openTerminal = openInDefaultTerminal,
    this.terminalStartGrace = const Duration(seconds: 60),
    this.terminalPoll = const Duration(milliseconds: 500),
    String? operatingSystem,
  }) : _os = operatingSystem ?? Platform.operatingSystem;

  final Fence fence;

  /// `<data folder>/scripts`, resolved lazily (path_provider is a plugin).
  final Future<Directory> Function() scriptsRoot;
  final FileSystemFolderScanner scanner;

  /// How long a cancelled script gets after SIGTERM before SIGKILL.
  final Duration killGrace;

  /// How long to wait for the pipes to close after exit before calling the
  /// tails partial (a grandchild may be holding them).
  final Duration drainGrace;

  /// How a search-mode wrapper reaches a terminal window.
  final TerminalOpener openTerminal;

  /// How long the terminal gets to start the wrapper before the run is
  /// called a failure. A cold Terminal launch measured 1 s; the very first
  /// launch on the development machine took over 30 s once and was never
  /// reproduced, hence the margin. Giving up REMOVES the wrapper, so a
  /// terminal that wakes later cannot run the script unwatched.
  final Duration terminalStartGrace;

  /// How often a search-mode run looks for the wrapper's files.
  final Duration terminalPoll;
  final String _os;

  Process? _current;

  /// The wrapper's pid while a search-mode run is live.
  int? _terminalPid;

  static const String failureNotExecutable = 'script is not executable';
  static const String failureNotFound = 'script file is missing';
  static const String failureFenceRejected = 'fence profile rejected';
  static const String failureDestination =
      'destination folder is not reachable';
  static const String failureStart = 'script could not be started';
  static const String failureTerminal = 'terminal did not start the script';
  static const String failureTerminalUnsupported =
      'a terminal run is not available on this platform';

  /// macOS only: the wrapper is a `.command` file and a POSIX shell. Linux
  /// has no one way to ask for "a terminal"; it arrives with that port.
  @override
  bool get supportsTerminal => _os == 'macos';

  @override
  Future<ScriptManifest> inspectScript(String path) async {
    final file = File(path);
    final bytes = await file.readAsBytes();
    final stat = await file.stat();
    return ScriptManifest(
      path: path,
      sha256: sha256.convert(bytes).toString(),
      text: utf8.decode(bytes, allowMalformed: true),
      permissions: parseScriptPermissions(
        utf8.decode(bytes, allowMalformed: true),
      ),
      isExecutable: _os == 'windows' || (stat.mode & 0x49) != 0, // 0o111
      searchMode: parseScriptSearchMode(
        utf8.decode(bytes, allowMalformed: true),
      ),
      terminal: parseScriptTerminal(utf8.decode(bytes, allowMalformed: true)),
    );
  }

  @override
  Future<String> scriptHomeFor(String sha256Hex) async {
    final root = await scriptsRoot();
    final short = sha256Hex.length > 16
        ? sha256Hex.substring(0, 16)
        : sha256Hex;
    final dir = Directory('${root.path}/$short');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  @override
  Future<FetchOutcome> run(
    FetchRequest request, {
    required void Function(FetchEvent event) onEvent,
    FetchCancellation? cancellation,
  }) async {
    final startedAt = DateTime.now();
    final clock = Stopwatch()..start();
    FetchOutcome fail(String why) {
      AppLog.info('Fetch: did not start ($why)');
      return FetchOutcome(
        startedAt: startedAt,
        duration: clock.elapsed,
        failure: why,
      );
    }

    if (request.terminal && !supportsTerminal) {
      return fail(failureTerminalUnsupported);
    }
    final script = File(request.scriptPath);
    if (!await script.exists()) return fail(failureNotFound);
    if (_os != 'windows' && ((await script.stat()).mode & 0x49) == 0) {
      return fail(failureNotExecutable);
    }

    final Map<String, FileSig> before;
    try {
      before = await scanner.statFiles(request.destination);
    } on FileSystemException {
      return fail(failureDestination);
    }

    final home = Directory(request.scriptHome);
    if (!await home.exists()) await home.create(recursive: true);
    final factsPath = '${home.path}/facts.json';
    await File(factsPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(fetchFactsJson(request)),
    );

    final scriptDir = script.parent.path;
    var (exe, args) = scriptCommand(_os, request.scriptPath, [factsPath]);
    if (request.fenceEnabled && fence.available) {
      final rules = await canonicalRules([
        ...request.fenceRules,
        FenceRule(path: scriptDir, write: false),
      ]);
      final pre = fence.preflight(rules);
      if (pre != null) {
        try {
          final check = await Process.run(pre.$1, pre.$2);
          if (check.exitCode != 0) return fail(failureFenceRejected);
        } on ProcessException {
          return fail(failureFenceRejected);
        }
      }
      (exe, args) = fence.wrap(exe, args, rules);
    }

    if (request.terminal) {
      final session = await _runInTerminal(
        exe,
        args,
        scriptDir: scriptDir,
        home: home,
        environment: fetchEnvironment(request),
        cancellation: cancellation,
        reportFile: request.reportFile,
      );
      if (session == null) return fail(failureTerminal);
      final diff = await _arrivalsSince(before, request.destination);
      final words = await _readReportFile(request.reportFile, onEvent);
      clock.stop();
      AppLog.info(
        'Fetch: ${request.isSearch ? 'search' : 'terminal'} exit '
        '${session.exitCode} after '
        '${clock.elapsed.inSeconds}s'
        '${session.cancelled ? ' (cancelled)' : ''}',
      );
      return FetchOutcome(
        startedAt: startedAt,
        duration: clock.elapsed,
        exitCode: session.exitCode,
        cancelled: session.cancelled,
        stdoutTail: words.lines,
        tailsPartial: words.partial,
        arrived: diff.arrived,
        modified: diff.modified,
        claimedFiles: words.claimed,
      );
    }

    final Process process;
    try {
      process = await Process.start(
        exe,
        args,
        workingDirectory: scriptDir,
        environment: fetchEnvironment(request),
      );
    } on ProcessException {
      return fail(failureStart);
    }
    _current = process;
    // A script that reads stdin would otherwise wait forever.
    unawaited(process.stdin.close().catchError((Object _) {}));

    final stdoutTail = BoundedTail();
    final stderrTail = BoundedTail();
    final claimed = <String>[];
    final outDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final event = parseProtocolLine(line);
          if (event == null) {
            stdoutTail.add(line);
            return;
          }
          if (event is FetchFileEvent) claimed.add(event.path);
          onEvent(event);
        })
        .asFuture<void>()
        .catchError((Object _) {});
    final errDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(stderrTail.add)
        .asFuture<void>()
        .catchError((Object _) {});

    var cancelled = false;
    int exitCode;
    final cancelFuture = cancellation?.whenCancelled;
    if (cancelFuture == null) {
      exitCode = await process.exitCode;
    } else {
      final first = await Future.any<int?>([
        process.exitCode,
        cancelFuture.then((_) => null),
      ]);
      if (first != null) {
        exitCode = first;
      } else {
        cancelled = true;
        process.kill(ProcessSignal.sigterm);
        try {
          exitCode = await process.exitCode.timeout(killGrace);
        } on TimeoutException {
          process.kill(ProcessSignal.sigkill);
          exitCode = await process.exitCode;
        }
      }
    }
    _current = null;

    var tailsPartial = false;
    try {
      await Future.wait([outDone, errDone]).timeout(drainGrace);
    } on TimeoutException {
      tailsPartial = true;
    }

    final (:arrived, :modified) = await _arrivalsSince(
      before,
      request.destination,
    );

    clock.stop();
    AppLog.info(
      'Fetch: exit $exitCode after ${clock.elapsed.inSeconds}s'
      '${cancelled ? ' (cancelled)' : ''}',
    );
    return FetchOutcome(
      startedAt: startedAt,
      duration: clock.elapsed,
      exitCode: exitCode,
      cancelled: cancelled,
      stdoutTail: stdoutTail.lines,
      stderrTail: stderrTail.lines,
      tailsPartial:
          tailsPartial || stdoutTail.truncated || stderrTail.truncated,
      arrived: arrived,
      modified: modified,
      claimedFiles: claimed,
    );
  }

  /// What appeared in, and what changed under, [destination] since [before]
  /// — the app's own listing, never the script's word.
  Future<({List<ArrivedFile> arrived, List<ArrivedFile> modified})>
  _arrivalsSince(Map<String, FileSig> before, String destination) async {
    try {
      final after = await scanner.statFiles(destination);
      final diff = diffArrivals(before, after);
      ArrivedFile toFile(ListedFile f) => ArrivedFile(
        path: f.path,
        size: f.sig.size,
        isVideo: FileSystemFolderScanner.isVideoOrSubtitleName(
          f.path.split('/').last,
        ),
      );
      return (
        arrived: diff.arrived.map(toFile).toList(),
        modified: diff.modified.map(toFile).toList(),
      );
    } on FileSystemException {
      // The destination vanished mid-run (a drive pulled): nothing to diff.
      return (arrived: const <ArrivedFile>[], modified: const <ArrivedFile>[]);
    }
  }

  /// How much of a report file is read: its END, like the tails.
  static const int reportFileMaxBytes = 64 * 1024;

  /// What a search-mode script left in its report file, read exactly as an
  /// episode run's stdout is: protocol lines are parsed (and reach
  /// [onEvent]), everything else is the bounded tail. UNTRUSTED text, never
  /// logged. A missing file is simply nothing said.
  static Future<({List<String> lines, bool partial, List<String> claimed})>
  _readReportFile(String? path, void Function(FetchEvent event) onEvent) async {
    const nothing = (lines: <String>[], partial: false, claimed: <String>[]);
    if (path == null) return nothing;
    try {
      final file = File(path);
      if (!await file.exists()) return nothing;
      final length = await file.length();
      final start = length > reportFileMaxBytes
          ? length - reportFileMaxBytes
          : 0;
      final bytes = await file
          .openRead(start)
          .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
      final tail = BoundedTail();
      final claimed = <String>[];
      final lines = const LineSplitter().convert(
        utf8.decode(bytes, allowMalformed: true),
      );
      // Cut mid-file: the first line is a fragment.
      for (final line in start > 0 ? lines.skip(1) : lines) {
        final event = parseProtocolLine(line);
        if (event == null) {
          tail.add(line);
          continue;
        }
        if (event is FetchFileEvent) claimed.add(event.path);
        onEvent(event);
      }
      return (
        lines: tail.lines,
        partial: start > 0 || tail.truncated,
        claimed: claimed,
      );
    } on FileSystemException {
      return nothing;
    }
  }

  /// Run [exe] in a terminal window and wait for it to end. Null when the
  /// terminal never started it. See [terminalWrapperScript] for the two files
  /// this watches.
  Future<({int exitCode, bool cancelled})?> _runInTerminal(
    String exe,
    List<String> args, {
    required String scriptDir,
    required Directory home,
    required Map<String, String> environment,
    required FetchCancellation? cancellation,
    required String? reportFile,
  }) async {
    final wrapper = File('${home.path}/terminal.command');
    final pidFile = File('${home.path}/terminal.pid');
    final exitFile = File('${home.path}/terminal.exit');
    // A previous run's files would read as this run's.
    for (final stale in [
      pidFile,
      exitFile,
      if (reportFile != null) File(reportFile),
    ]) {
      if (await stale.exists()) await stale.delete();
    }
    await wrapper.writeAsString(
      terminalWrapperScript(
        exe: exe,
        args: args,
        workingDirectory: scriptDir,
        environment: environment,
        pidPath: pidFile.path,
        exitPath: exitFile.path,
      ),
    );
    try {
      final chmod = await Process.run('/bin/chmod', ['755', wrapper.path]);
      if (chmod.exitCode != 0) return null;
    } on ProcessException {
      return null;
    }
    if (!await openTerminal(wrapper.path)) return null;

    final waited = Stopwatch()..start();
    int? pid;
    var cancelled = false;
    Duration? termAt;
    var killed = false;
    var goneFor = 0;
    try {
      while (true) {
        if (await exitFile.exists()) {
          final code = int.tryParse((await exitFile.readAsString()).trim());
          return (exitCode: code ?? -1, cancelled: cancelled);
        }
        if (pid == null && await pidFile.exists()) {
          pid = int.tryParse((await pidFile.readAsString()).trim());
          _terminalPid = pid;
        }
        if (pid == null) {
          // Not started yet. Cancel, or the grace running out, withdraws the
          // wrapper first: a terminal that got to it later would run the
          // script with nobody watching — no Cancel, no report, no scan
          // guard.
          final cancelledEarly = cancellation?.isCancelled ?? false;
          if (cancelledEarly || waited.elapsed > terminalStartGrace) {
            if (await wrapper.exists()) await wrapper.delete();
            // The wrapper may have started in the instant before the delete.
            if (!await pidFile.exists()) {
              return cancelledEarly ? (exitCode: -1, cancelled: true) : null;
            }
          }
        } else {
          if (cancellation?.isCancelled ?? false) {
            cancelled = true;
            if (termAt == null) {
              await _signalSession(pid, 'TERM');
              termAt = waited.elapsed;
            } else if (!killed && waited.elapsed - termAt > killGrace) {
              await _signalSession(pid, 'KILL');
              killed = true;
            }
          }
          // The wrapper gone with no exit code written (killed outright, or
          // the machine's terminal app quit): seen on two polls running so a
          // wrapper that is just then writing its code is not misread.
          if (!await _alive(pid)) {
            if (++goneFor >= 2) {
              return (exitCode: killed ? -9 : -1, cancelled: cancelled);
            }
          } else {
            goneFor = 0;
          }
        }
        final cancel = cancellation;
        await Future.any<void>([
          Future<void>.delayed(terminalPoll),
          // Cancel acts at once rather than at the next poll.
          if (cancel != null && !cancel.isCancelled) cancel.whenCancelled,
        ]);
      }
    } finally {
      _terminalPid = null;
    }
  }

  /// Signal the terminal session: the wrapper's process GROUP (the script is
  /// in it), or — when the wrapper is not a group leader, as under a test's
  /// plain `sh` — its children and then the wrapper itself.
  static Future<void> _signalSession(int pid, String signal) async {
    try {
      final group = await Process.run('/bin/kill', ['-$signal', '-$pid']);
      if (group.exitCode == 0) return;
      await Process.run('/usr/bin/pkill', ['-$signal', '-P', '$pid']);
      await Process.run('/bin/kill', ['-$signal', '$pid']);
    } on ProcessException {
      // No such tool: nothing to signal with. The liveness check still ends
      // the wait when the session goes away by itself.
    }
  }

  static Future<bool> _alive(int pid) async {
    try {
      return (await Process.run('/bin/kill', ['-0', '$pid'])).exitCode == 0;
    } on ProcessException {
      return true;
    }
  }

  @override
  Future<void> terminate() async {
    _current?.kill(ProcessSignal.sigterm);
    final pid = _terminalPid;
    if (pid != null) await _signalSession(pid, 'TERM');
  }

  /// Rules the OS will actually match: absolute, existing, symlinks resolved
  /// (`/tmp` → `/private/tmp`). A rule for a folder that does not exist is
  /// dropped — it cannot be fenced and would only be noise in the profile.
  static Future<List<FenceRule>> canonicalRules(List<FenceRule> rules) async {
    final out = <FenceRule>[];
    for (final r in rules) {
      if (!r.path.startsWith('/')) continue;
      final dir = Directory(r.path);
      if (!await dir.exists()) continue;
      out.add(
        FenceRule(path: await dir.resolveSymbolicLinks(), write: r.write),
      );
    }
    return out;
  }
}
