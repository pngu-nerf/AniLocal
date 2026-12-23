@TestOn('mac-os')
library;

import 'dart:io';

import 'package:anilocal/data/fetch/fence.dart';
import 'package:anilocal/data/fetch/process_fetch_runner.dart';
import 'package:anilocal/domain/fetch_cancellation.dart';
import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:anilocal/domain/models/fetch_request.dart';
import 'package:flutter_test/flutter_test.dart';

/// Search mode, for REAL: the wrapper handed to whichever app opens
/// `.command` files, the script FENCED inside that terminal, and Cancel sent
/// to the terminal's process group. `test/fetch_runner_test.dart` runs the
/// same wrapper under a plain `sh`, which proves the files and the exit code
/// but none of the three things only a terminal has: that it starts the
/// wrapper at all, that the script's stdin is a tty it may control from
/// inside the fence, and that the wrapper is a process-group leader.
///
/// Lives OUTSIDE `test/` — it OPENS TERMINAL WINDOWS on the machine it runs
/// on. Two close by themselves; the one whose script exits 5 waits for
/// Return (that is the rule it proves) — press it, or close the window. Run it deliberately on a Mac:
///
///   flutter test test_live/fetch_search_terminal_live_test.dart
void main() {
  late Directory root;
  late Directory dest;
  late Directory scripts;
  late ProcessFetchRunner runner;

  setUp(() async {
    // /tmp, not Directory.systemTemp — see `fetch_fence_live_test.dart`.
    root = await Directory('/tmp').createTemp('anilocal-fetch-search');
    dest = Directory('${root.path}/dest')..createSync();
    scripts = Directory('${root.path}/scripts')..createSync();
    runner = ProcessFetchRunner(
      fence: const MacSandboxFence(),
      scriptsRoot: () async => scripts,
    );
  });

  tearDown(() => root.delete(recursive: true));

  Future<String> script(String body) async {
    final file = File('${root.path}/fetch.sh');
    await file.writeAsString('#!/bin/sh\n# anilocal: mode search\n$body\n');
    await Process.run('chmod', ['+x', file.path]);
    return file.path;
  }

  FetchRequest search(String scriptPath) => FetchRequest.search(
    destination: dest.path,
    scriptPath: scriptPath,
    scriptHome: '${scripts.path}/home',
    fenceRules: [
      FenceRule(path: dest.path, write: true),
      FenceRule(path: '${scripts.path}/home', write: true),
    ],
  );

  test('a terminal starts the fenced script on a tty it can control; the exit '
      'code and the arrival come back; the fence still holds', () async {
    final s = await script('''
H="${scripts.path}/home"
if [ -t 0 ]; then echo tty > "\$H/stdin"; else echo not-a-tty > "\$H/stdin"; fi
if stty -echo 2>/dev/null; then stty echo; echo ok > "\$H/stty"; else echo refused > "\$H/stty"; fi
echo "\$ANILOCAL_MODE" > "\$H/mode"
mkdir -p "${dest.path}/New Show" && echo x > "${dest.path}/New Show/01.mkv"
if echo x > "${root.path}/outside" 2>/dev/null; then echo wrote > "\$H/outside"; else echo refused > "\$H/outside"; fi
echo "AniLocal live test: this window can be closed."
exit 5
''');
    final out = await runner
        .run(search(s), onEvent: (_) {})
        .timeout(const Duration(seconds: 60));
    String read(String name) =>
        File('${scripts.path}/home/$name').readAsStringSync().trim();
    expect(out.failure, isNull, reason: 'the terminal started the wrapper');
    expect(out.exitCode, 5);
    expect(read('stdin'), 'tty');
    expect(read('stty'), 'ok', reason: 'ioctl on the tty, inside the fence');
    expect(read('mode'), 'search');
    expect(out.arrived.single.path, endsWith('/New Show/01.mkv'));
    expect(read('outside'), 'refused', reason: 'fenced in the terminal too');
  }, timeout: const Timeout(Duration(seconds: 90)));

  /// Whether any Terminal.app window is still on [tty].
  Future<bool> terminalWindowOn(String tty) async {
    final r = await Process.run('/usr/bin/osascript', [
      '-e',
      'tell application "Terminal" to count '
          '(every window whose tty of selected tab is "$tty")',
    ]);
    return (int.tryParse('${r.stdout}'.trim()) ?? 0) > 0;
  }

  test('a run that ends well closes its own Terminal window, and its closing '
      'words come back through the report file', () async {
    final s = await script('''
tty > "${scripts.path}/home/tty"
echo "\$TERM_PROGRAM" > "${scripts.path}/home/term"
echo "Fetched nothing; this was a live test." > "\$ANILOCAL_REPORT_FILE"
echo "AniLocal live test: this window closes by itself."
exit 0
''');
    final out = await runner
        .run(search(s), onEvent: (_) {})
        .timeout(const Duration(seconds: 60));
    expect(out.exitCode, 0);
    expect(out.stdoutTail, ['Fetched nothing; this was a live test.']);
    final term = File('${scripts.path}/home/term').readAsStringSync().trim();
    final tty = File('${scripts.path}/home/tty').readAsStringSync().trim();
    if (term != 'Apple_Terminal') {
      markTestSkipped('.command opens in $term here, not Terminal.app');
      return;
    }
    // The closer waits a second after the shell has exited.
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(await terminalWindowOn(tty), isFalse);
  }, timeout: const Timeout(Duration(seconds: 90)));

  test(
    'Cancel signals the terminal session: a bare `sleep` dies with it',
    () async {
      // No trap and no `wait`: only a signal delivered to the script's own
      // process (the group) can end this before the 120 s are up.
      final s = await script(
        'tty > "${scripts.path}/home/tty"; '
        'echo "AniLocal live test: cancelling…"; sleep 120',
      );
      final cancel = FetchCancellation();
      final run = runner.run(search(s), onEvent: (_) {}, cancellation: cancel);
      final pid = File('${scripts.path}/home/terminal.pid');
      while (!pid.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      final clock = Stopwatch()..start();
      cancel.cancel();
      final out = await run.timeout(const Duration(seconds: 30));
      expect(out.cancelled, isTrue);
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
      // 143 is the WRAPPER's record of how the script died: it survived the
      // group signal itself. (-1 would mean it went down with the script.)
      expect(out.exitCode, 143);
      final tty = File('${scripts.path}/home/tty').readAsStringSync().trim();
      await Future<void>.delayed(const Duration(seconds: 4));
      expect(await terminalWindowOn(tty), isFalse, reason: 'cancelled: closes');
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
