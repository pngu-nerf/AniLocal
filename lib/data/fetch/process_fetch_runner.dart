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
class ProcessFetchRunner implements FetchRunner {
  ProcessFetchRunner({
    required this.fence,
    required this.scriptsRoot,
    this.scanner = const FileSystemFolderScanner(),
    this.killGrace = const Duration(seconds: 5),
    this.drainGrace = const Duration(seconds: 2),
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
  final String _os;

  Process? _current;

  static const String failureNotExecutable = 'script is not executable';
  static const String failureNotFound = 'script file is missing';
  static const String failureFenceRejected = 'fence profile rejected';
  static const String failureDestination =
      'destination folder is not reachable';
  static const String failureStart = 'script could not be started';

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

    var arrived = const <ArrivedFile>[];
    var modified = const <ArrivedFile>[];
    try {
      final after = await scanner.statFiles(request.destination);
      final diff = diffArrivals(before, after);
      ArrivedFile toFile(ListedFile f) => ArrivedFile(
        path: f.path,
        size: f.sig.size,
        isVideo: FileSystemFolderScanner.isVideoOrSubtitleName(
          f.path.split('/').last,
        ),
      );
      arrived = diff.arrived.map(toFile).toList();
      modified = diff.modified.map(toFile).toList();
    } on FileSystemException {
      // The destination vanished mid-run (a drive pulled): nothing to diff.
    }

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

  @override
  Future<void> terminate() async {
    _current?.kill(ProcessSignal.sigterm);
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
