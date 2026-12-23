@TestOn('mac-os || linux')
library;

import 'dart:async';
import 'dart:io';

import 'package:anilocal/data/fetch/fence.dart';
import 'package:anilocal/data/fetch/process_fetch_runner.dart';
import 'package:anilocal/diagnostics/app_log.dart';
import 'package:anilocal/domain/fetch_cancellation.dart';
import 'package:anilocal/domain/fetch_protocol.dart';
import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:anilocal/domain/models/fetch_request.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:flutter_test/flutter_test.dart';

/// The process runner against REAL `/bin/sh` scripts in a temp folder, with no
/// fence: exit codes, the protocol, the bounded tails, the pipe-deadlock
/// regression, cancel, kill, the arrival diff, the environment, the hash.
/// (The fence itself is `test_live/fetch_fence_live_test.dart`.)
void main() {
  late Directory root;
  late Directory dest;
  late Directory scripts;
  late ProcessFetchRunner runner;

  setUp(() async {
    AppLog.reset();
    root = await Directory.systemTemp.createTemp('fetch-runner');
    dest = Directory('${root.path}/dest')..createSync();
    scripts = Directory('${root.path}/scripts')..createSync();
    runner = ProcessFetchRunner(
      fence: const NoFence(),
      scriptsRoot: () async => scripts,
      killGrace: const Duration(milliseconds: 500),
      drainGrace: const Duration(milliseconds: 500),
    );
  });

  tearDown(() => root.delete(recursive: true));

  Future<String> script(String body, {bool executable = true}) async {
    final file = File('${root.path}/fetch.sh');
    await file.writeAsString('#!/bin/sh\n$body\n');
    // Rewriting a file keeps its mode, so set it explicitly either way.
    await Process.run('chmod', [executable ? '+x' : '-x', file.path]);
    return file.path;
  }

  FetchRequest request(String scriptPath, {String? home}) => FetchRequest(
    series: const Series(
      seriesId: 7,
      titles: Titles(romaji: 'Dragon Ball', native: 'ドラゴンボール'),
      episodeCount: 12,
    ),
    episode: 4,
    destination: dest.path,
    scriptPath: scriptPath,
    scriptHome: home ?? '${scripts.path}/home',
    fenceEnabled: false,
  );

  test(
    'exit code, duration, and one log line with nothing from the script',
    () async {
      final s = await script('echo "secret token 123" >&2; exit 3');
      final out = await runner.run(request(s), onEvent: (_) {});
      expect(out.exitCode, 3);
      expect(out.succeeded, isFalse);
      expect(out.failure, isNull);
      expect(out.stderrTail, ['secret token 123']);
      final log = AppLog.dump();
      expect(log, contains('Fetch: exit 3'));
      expect(log, isNot(contains('secret token')));
      expect(log, isNot(contains('fetch.sh')));
    },
  );

  test('protocol lines reach onEvent; everything else is the tail', () async {
    final s = await script('''
echo "anilocal: status Connecting"
echo "plain line"
echo "anilocal: progress 50"
echo "anilocal: file \$1"
echo "anilocal: nonsense here"
''');
    final events = <FetchEvent>[];
    final out = await runner.run(request(s), onEvent: events.add);
    expect(out.exitCode, 0);
    expect(events, [
      const FetchStatusEvent('Connecting'),
      const FetchProgressEvent(50),
      isA<FetchFileEvent>(),
    ]);
    expect(out.stdoutTail, ['plain line', 'anilocal: nonsense here']);
    expect(out.claimedFiles, hasLength(1));
    expect(out.claimedFiles.single, endsWith('/facts.json'));
  });

  test(
    'a megabyte on BOTH pipes completes (the pipe-deadlock regression)',
    () async {
      final s = await script('''
i=0
while [ \$i -lt 20000 ]; do
  echo "out line \$i some padding to make it longer than it needs to be"
  echo "err line \$i some padding to make it longer than it needs to be" >&2
  i=\$((i+1))
done
''');
      final out = await runner
          .run(request(s), onEvent: (_) {})
          .timeout(const Duration(seconds: 30));
      expect(out.exitCode, 0);
      expect(out.stdoutTail, hasLength(kFetchTailLines));
      expect(out.stderrTail.last, startsWith('err line 19999'));
      expect(out.tailsPartial, isTrue, reason: 'the tails were cut');
    },
  );

  test('the facts file is argv[1]; HOME and TMPDIR are the script home; '
      'the environment is ASCII', () async {
    final s = await script(r'''
echo "facts=$1"
echo "home=$HOME"
echo "tmp=$TMPDIR"
echo "ep=$ANILOCAL_EPISODE api=$ANILOCAL_FETCH_API"
env | grep -c 'ドラゴン' || true
''');
    final out = await runner.run(request(s), onEvent: (_) {});
    final home = '${scripts.path}/home';
    expect(out.stdoutTail[0], 'facts=$home/facts.json');
    expect(out.stdoutTail[1], 'home=$home');
    expect(out.stdoutTail[2], 'tmp=$home');
    expect(out.stdoutTail[3], 'ep=4 api=$kFetchApiVersion');
    expect(out.stdoutTail[4], '0', reason: 'the native title is not in env');
    final facts = File('$home/facts.json').readAsStringSync();
    expect(facts, contains('ドラゴンボール'));
    expect(facts, contains('"episode": 4'));
  });

  test('the working directory is the script\'s own folder', () async {
    final s = await script('pwd');
    final out = await runner.run(request(s), onEvent: (_) {});
    expect(
      Directory(out.stdoutTail.single).resolveSymbolicLinksSync(),
      root.resolveSymbolicLinksSync(),
    );
  });

  test('a script that reads stdin does not hang', () async {
    final s = await script('read line; echo "got:\$line"; exit 0');
    final out = await runner
        .run(request(s), onEvent: (_) {})
        .timeout(const Duration(seconds: 10));
    expect(out.exitCode, 0);
  });

  test('arrivals: new files in the destination, non-video flagged, '
      'sidecars not, rewritten files listed as modified', () async {
    File('${dest.path}/old.mkv').writeAsStringSync('old');
    final s = await script('''
echo new > "${dest.path}/Show - 04.mkv"
echo sub > "${dest.path}/Show - 04.ass"
echo junk > "${dest.path}/installer.exe"
echo rewritten-longer > "${dest.path}/old.mkv"
''');
    final out = await runner.run(request(s), onEvent: (_) {});
    final byName = {for (final f in out.arrived) f.path.split('/').last: f};
    expect(
      byName.keys,
      containsAll(['Show - 04.mkv', 'Show - 04.ass', 'installer.exe']),
    );
    expect(byName['Show - 04.mkv']!.isVideo, isTrue);
    expect(
      byName['Show - 04.ass']!.isVideo,
      isTrue,
      reason: 'a subtitle sidecar',
    );
    expect(byName['installer.exe']!.isVideo, isFalse);
    expect(out.modified.map((f) => f.path.split('/').last), ['old.mkv']);
    expect(out.arrived.any((f) => f.path.endsWith('old.mkv')), isFalse);
  });

  test('cancel sends TERM; a script that traps it gets to clean up', () async {
    final marker = '${root.path}/cleaned';
    // The pattern the contract documents: run the long step as a child and
    // `wait` for it, because a POSIX shell only runs a trap once the
    // foreground command returns — a bare `sleep 30` would swallow the TERM
    // for 30 s and the trap would never get its chance before the kill.
    final s = await script('''
sleep 30 &
CHILD=\$!
trap 'kill \$CHILD 2>/dev/null; touch "$marker"; exit 143' TERM
echo "anilocal: status waiting"
wait \$CHILD
''');
    final cancel = FetchCancellation();
    final events = <FetchEvent>[];
    final run = runner.run(
      request(s),
      onEvent: (e) {
        events.add(e);
        if (e is FetchStatusEvent) cancel.cancel();
      },
      cancellation: cancel,
    );
    final out = await run.timeout(const Duration(seconds: 15));
    expect(out.cancelled, isTrue);
    expect(out.succeeded, isFalse);
    // The marker proves the script was given its chance to clean up.
    expect(File(marker).existsSync(), isTrue);
    expect(out.exitCode, 143);
  });

  test('a script that ignores TERM is killed after the grace period', () async {
    final s = await script('''
trap '' TERM
echo "anilocal: status stubborn"
sleep 30
''');
    final cancel = FetchCancellation();
    final clock = Stopwatch()..start();
    final out = await runner
        .run(
          request(s),
          onEvent: (e) {
            if (e is FetchStatusEvent) cancel.cancel();
          },
          cancellation: cancel,
        )
        .timeout(const Duration(seconds: 15));
    expect(out.cancelled, isTrue);
    expect(out.exitCode, isNegative, reason: 'a signal death is negative');
    expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test(
    'a non-executable script is a failure in the app\'s words, not a crash',
    () async {
      final s = await script('exit 0', executable: false);
      final out = await runner.run(request(s), onEvent: (_) {});
      expect(out.failure, ProcessFetchRunner.failureNotExecutable);
      expect(out.exitCode, isNull);
      expect(
        AppLog.dump(),
        isNot(contains(s)),
        reason: 'no script path in the log',
      );
    },
  );

  test(
    'a missing script and an unreachable destination are failures too',
    () async {
      final missing = await runner.run(
        request('${root.path}/nope.sh'),
        onEvent: (_) {},
      );
      expect(missing.failure, ProcessFetchRunner.failureNotFound);
      final s = await script('exit 0');
      final gone = await runner.run(
        FetchRequest(
          series: const Series(seriesId: 1, titles: Titles(romaji: 'x')),
          episode: 1,
          destination: '${root.path}/absent',
          scriptPath: s,
          scriptHome: '${scripts.path}/h',
          fenceEnabled: false,
        ),
        onEvent: (_) {},
      );
      expect(gone.failure, ProcessFetchRunner.failureDestination);
    },
  );

  test(
    'inspectScript: the hash matches shasum, the text and header are read',
    () async {
      final s = await script('# anilocal: read /Volumes/NAS\necho hi');
      final m = await runner.inspectScript(s);
      final shasum = await Process.run('shasum', ['-a', '256', s]);
      expect(m.sha256, (shasum.stdout as String).split(' ').first);
      expect(m.text, contains('echo hi'));
      expect(m.permissions.single.path, '/Volumes/NAS');
      expect(m.isExecutable, isTrue);
      final plain = await script('echo hi', executable: false);
      expect((await runner.inspectScript(plain)).isExecutable, isFalse);
    },
  );

  test('scriptHomeFor: a folder per hash prefix, created on demand', () async {
    final home = await runner.scriptHomeFor('abcdef0123456789ffffffff');
    expect(home, '${scripts.path}/abcdef0123456789');
    expect(Directory(home).existsSync(), isTrue);
  });

  test('canonicalRules: absolute + existing only, symlinks resolved', () async {
    final real = Directory('${root.path}/real')..createSync();
    final link = Link('${root.path}/link')..createSync(real.path);
    final rules = await ProcessFetchRunner.canonicalRules([
      FenceRule(path: link.path, write: true),
      FenceRule(path: '${root.path}/absent', write: true),
      const FenceRule(path: 'relative', write: false),
    ]);
    expect(rules, hasLength(1));
    expect(rules.single.path, real.resolveSymbolicLinksSync());
    expect(rules.single.write, isTrue);
  });

  test('terminate() stops a running script and returns promptly', () async {
    final s = await script('echo "anilocal: status up"; sleep 30');
    final started = Completer<void>();
    final run = runner.run(
      request(s),
      onEvent: (e) {
        if (e is FetchStatusEvent && !started.isCompleted) started.complete();
      },
    );
    await started.future;
    final clock = Stopwatch()..start();
    await runner.terminate();
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
    final out = await run.timeout(const Duration(seconds: 10));
    expect(out.exitCode, isNot(0));
  });

  // Search mode with NO terminal: the opener runs the wrapper under a plain
  // `sh`, which is everything a terminal does for it except the keyboard and
  // the process group (so Cancel takes the fallback path here; the group
  // path is the one a real terminal gives — `docs/runtime-walkthrough.md`).
  group('search mode', () {
    late ProcessFetchRunner terminal;

    ProcessFetchRunner withOpener(
      TerminalOpener open, {
      Duration startGrace = const Duration(seconds: 10),
    }) => ProcessFetchRunner(
      fence: const NoFence(),
      scriptsRoot: () async => scripts,
      killGrace: const Duration(milliseconds: 500),
      openTerminal: open,
      terminalStartGrace: startGrace,
      terminalPoll: const Duration(milliseconds: 50),
      // The wrapper is POSIX `sh`; said outright so the suite's Linux run
      // exercises it too, where the app itself does not offer the mode yet.
      operatingSystem: 'macos',
    );

    FetchRequest search(String scriptPath) => FetchRequest.search(
      destination: dest.path,
      scriptPath: scriptPath,
      scriptHome: '${scripts.path}/home',
      fenceEnabled: false,
    );

    setUp(() {
      terminal = withOpener((wrapper) async {
        unawaited(Process.start('/bin/sh', [wrapper]));
        return true;
      });
    });

    test('offered on macOS only', () async {
      expect(terminal.supportsTerminal, isTrue);
      final linux = ProcessFetchRunner(
        fence: const NoFence(),
        scriptsRoot: () async => scripts,
        operatingSystem: 'linux',
      );
      expect(linux.supportsTerminal, isFalse);
      final s = await script('exit 0');
      final out = await linux.run(search(s), onEvent: (_) {});
      expect(out.failure, ProcessFetchRunner.failureTerminalUnsupported);
    });

    test('inspectScript reads the declaration', () async {
      final yes = await script('# anilocal: mode search\nexit 0');
      expect((await terminal.inspectScript(yes)).searchMode, isTrue);
      final no = await script('exit 0');
      expect((await terminal.inspectScript(no)).searchMode, isFalse);
    });

    test('runs through the wrapper: mode-search facts with no show, the '
        'script\'s own exit code, and what arrived', () async {
      final s = await script('''
cp "\$1" "\$HOME/seen.json"
echo "\$ANILOCAL_MODE:\${ANILOCAL_EPISODE-unset}" > "\$HOME/env"
pwd > "\$HOME/cwd"
mkdir -p "${dest.path}/New Show"
echo x > "${dest.path}/New Show/01.mkv"
exit 3
''');
      final out = await terminal
          .run(search(s), onEvent: (_) {})
          .timeout(const Duration(seconds: 15));
      expect(out.failure, isNull);
      expect(out.exitCode, 3);
      expect(out.cancelled, isFalse);
      expect(out.arrived.single.path, endsWith('/New Show/01.mkv'));
      expect(out.stdoutTail, isEmpty, reason: 'the output is the terminal\'s');

      final home = '${scripts.path}/home';
      final facts = File('$home/seen.json').readAsStringSync();
      expect(facts, contains('"mode": "search"'));
      expect(facts, contains('"show": null'));
      expect(facts, contains('"episode": null'));
      expect(File('$home/env').readAsStringSync().trim(), 'search:unset');
      expect(
        File('$home/cwd').readAsStringSync().trim(),
        endsWith(root.path.split('/').last),
        reason: 'the script\'s own folder, as for a silent run',
      );
      expect(AppLog.dump(), contains('Fetch: search exit 3'));
    });

    test('the report file is the way back: its lines are the report\'s '
        'output, protocol lines are parsed, a stale one is not read', () async {
      final home = Directory('${scripts.path}/home')..createSync();
      File('${home.path}/terminal-report.txt').writeAsStringSync('stale\n');
      final s = await script('''
[ -e "\$ANILOCAL_REPORT_FILE" ] && exit 9
{
  echo "Fetched 2 episodes of New Show."
  echo "anilocal: file ${dest.path}/New Show/01.mkv"
  echo "Episode 3 is not out yet."
} > "\$ANILOCAL_REPORT_FILE"
exit 0
''');
      final events = <FetchEvent>[];
      final out = await terminal
          .run(search(s), onEvent: events.add)
          .timeout(const Duration(seconds: 15));
      expect(out.exitCode, 0, reason: 'the stale report was removed first');
      expect(out.stdoutTail, [
        'Fetched 2 episodes of New Show.',
        'Episode 3 is not out yet.',
      ]);
      expect(out.claimedFiles, ['${dest.path}/New Show/01.mkv']);
      expect(events.single, isA<FetchFileEvent>());
      expect(out.tailsPartial, isFalse);
      expect(AppLog.dump(), isNot(contains('New Show')));
    });

    test('a long report keeps its END; no report is nothing said', () async {
      final s = await script('''
i=0
while [ \$i -lt 200 ]; do echo "line \$i" >> "\$ANILOCAL_REPORT_FILE"; i=\$((i+1)); done
exit 0
''');
      final out = await terminal
          .run(search(s), onEvent: (_) {})
          .timeout(const Duration(seconds: 15));
      expect(out.stdoutTail, hasLength(kFetchTailLines));
      expect(out.stdoutTail.last, 'line 199');
      expect(out.tailsPartial, isTrue);

      final quiet = await script('exit 0');
      final none = await terminal
          .run(search(quiet), onEvent: (_) {})
          .timeout(const Duration(seconds: 15));
      expect(none.stdoutTail, isEmpty);
      expect(none.tailsPartial, isFalse);
    });

    test(
      'an EPISODE run that asked for a terminal takes the same road: the '
      'ordinary facts, its exit code, its arrival, its closing words',
      () async {
        final s = await script('''
cp "\$1" "\$HOME/seen.json"
echo "\$ANILOCAL_MODE:\$ANILOCAL_EPISODE:\$ANILOCAL_DRY_RUN" > "\$HOME/env"
echo x > "${dest.path}/Dragon Ball - 04.mkv"
echo "Fetched episode 4." > "\$ANILOCAL_REPORT_FILE"
exit 0
''');
        final episode = FetchRequest(
          series: const Series(
            seriesId: 7,
            titles: Titles(romaji: 'Dragon Ball'),
          ),
          episode: 4,
          destination: dest.path,
          scriptPath: s,
          scriptHome: '${scripts.path}/home',
          fenceEnabled: false,
          terminal: true,
        );
        final out = await terminal
            .run(episode, onEvent: (_) {})
            .timeout(const Duration(seconds: 15));
        expect(out.succeeded, isTrue);
        expect(out.arrived.single.path, endsWith('/Dragon Ball - 04.mkv'));
        expect(out.stdoutTail, ['Fetched episode 4.']);
        final home = '${scripts.path}/home';
        final facts = File('$home/seen.json').readAsStringSync();
        expect(facts, contains('"mode": "episode"'));
        expect(facts, contains('"romaji": "Dragon Ball"'));
        expect(File('$home/env').readAsStringSync().trim(), 'episode:4:0');
        expect(AppLog.dump(), contains('Fetch: terminal exit 0'));
      },
    );

    test(
      'a request that did not ask stays silent: no wrapper, no terminal',
      () async {
        var opened = 0;
        final counting = withOpener((_) async {
          opened++;
          return true;
        });
        final s = await script('echo hello; exit 0');
        final out = await counting.run(request(s), onEvent: (_) {});
        expect(out.stdoutTail, ['hello']);
        expect(opened, 0);
        expect(
          File('${scripts.path}/home/terminal.command').existsSync(),
          isFalse,
        );
      },
    );

    test('Cancel reaches the script, which gets to clean up', () async {
      final marker = '${root.path}/cleaned';
      final s = await script('''
sleep 30 &
CHILD=\$!
trap 'kill \$CHILD 2>/dev/null; touch "$marker"; exit 143' TERM
wait \$CHILD
''');
      final cancel = FetchCancellation();
      final run = terminal.run(
        search(s),
        onEvent: (_) {},
        cancellation: cancel,
      );
      // Once the wrapper has announced itself the script is about to start.
      final pid = File('${scripts.path}/home/terminal.pid');
      while (!pid.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      cancel.cancel();
      final out = await run.timeout(const Duration(seconds: 15));
      expect(out.cancelled, isTrue);
      expect(out.succeeded, isFalse);
      expect(File(marker).existsSync(), isTrue);
      expect(out.exitCode, 143);
    });

    test('a session that dies without recording an exit code ends the wait '
        '(the terminal app quit, the wrapper was killed)', () async {
      // Short, because killing the wrapper orphans it: it ends by itself.
      final s = await script('sleep 3');
      final run = terminal.run(search(s), onEvent: (_) {});
      final pidFile = File('${scripts.path}/home/terminal.pid');
      while (!pidFile.existsSync() ||
          pidFile.readAsStringSync().trim().isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final pid = int.parse(pidFile.readAsStringSync().trim());
      // The WRAPPER, outright: it never gets to write the exit code.
      Process.killPid(pid, ProcessSignal.sigkill);
      final out = await run.timeout(const Duration(seconds: 15));
      expect(out.exitCode, -1);
      expect(out.succeeded, isFalse);
      expect(out.cancelled, isFalse);
    });

    test('a terminal that cannot be opened, or never starts the wrapper, is '
        'the app\'s failure — not a hang', () async {
      final s = await script('exit 0');
      final refused = withOpener((_) async => false);
      expect(
        (await refused.run(search(s), onEvent: (_) {})).failure,
        ProcessFetchRunner.failureTerminal,
      );
      final silent = withOpener(
        (_) async => true,
        startGrace: const Duration(milliseconds: 200),
      );
      final out = await silent
          .run(search(s), onEvent: (_) {})
          .timeout(const Duration(seconds: 10));
      expect(out.failure, ProcessFetchRunner.failureTerminal);
      expect(
        File('${scripts.path}/home/terminal.command').existsSync(),
        isFalse,
        reason: 'withdrawn: a terminal that wakes later runs nothing',
      );
    });

    test('Cancel before the terminal has started anything ends the run at '
        'once and withdraws the wrapper, so it cannot start later', () async {
      final s = await script('exit 0');
      final slow = withOpener((_) async => true);
      final cancel = FetchCancellation();
      final run = slow.run(search(s), onEvent: (_) {}, cancellation: cancel);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      cancel.cancel();
      final out = await run.timeout(const Duration(seconds: 5));
      expect(out.cancelled, isTrue);
      expect(out.failure, isNull);
      expect(
        File('${scripts.path}/home/terminal.command').existsSync(),
        isFalse,
      );
    });

    test('a previous run\'s exit code is not read as this run\'s', () async {
      final home = Directory('${scripts.path}/home')..createSync();
      File('${home.path}/terminal.exit').writeAsStringSync('7\n');
      final s = await script('exit 0');
      final out = await terminal
          .run(search(s), onEvent: (_) {})
          .timeout(const Duration(seconds: 15));
      expect(out.exitCode, 0);
    });
  });

  group('terminalWrapperScript', () {
    test('quotes every word; a quote in a path cannot end the word', () {
      expect(shQuote("it's"), "'it'\\''s'");
      final w = terminalWrapperScript(
        exe: '/usr/bin/sandbox-exec',
        args: const [
          '-p',
          '(deny default)\n(allow "x")',
          "/s/it's.sh",
          '/f.json',
        ],
        workingDirectory: "/s/My Scripts",
        environment: const {'ANILOCAL_MODE': 'search', 'HOME': '/h h'},
        pidPath: '/h h/terminal.pid',
        exitPath: '/h h/terminal.exit',
      );
      expect(w, startsWith('#!/bin/sh\n'));
      expect(w, contains("cd '/s/My Scripts' || finish 126"));
      expect(w, contains("export ANILOCAL_MODE='search'"));
      expect(w, contains("export HOME='/h h'"));
      expect(
        w,
        contains(
          "'/usr/bin/sandbox-exec' '-p' '(deny default)\n(allow \"x\")' "
          "'/s/it'\\''s.sh' '/f.json'",
        ),
      );
      expect(w, contains("> '/h h/terminal.pid'"));
      expect(
        w,
        contains("mv -f '/h h/terminal.exit.tmp' '/h h/terminal.exit'"),
      );
      // The wrapper outlives a closed window or Ctrl-C long enough to record
      // how the script ended.
      expect(w, contains("trap ':' HUP INT TERM"));
      // The window: held for Return only on a failure and only on a real
      // terminal; Terminal.app's is then closed by its own tty.
      expect(w, contains(r'if [ "$1" != 0 ] && [ "$1" != 143 ] && [ -t 0 ]'));
      expect(w, contains('Press Return to close this window.'));
      expect(w, contains(r'[ "$TERM_PROGRAM" = Apple_Terminal ]'));
      expect(
        w,
        contains(
          r'close (every window whose tty of selected tab is '
          r'\"$ANILOCAL_TTY\")',
        ),
      );
      // …once the terminal's own shell has gone, never on a fixed delay.
      expect(w, contains(r'ANILOCAL_SHELL=$PPID'));
      expect(w, contains(r'while kill -0 "$ANILOCAL_SHELL" 2>/dev/null'));
      expect(w, contains('exit 0'));
      expect(w.trimRight(), endsWith(r'finish $?'));
    });
  });
}
