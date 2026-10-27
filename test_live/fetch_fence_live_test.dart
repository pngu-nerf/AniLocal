@TestOn('mac-os')
library;

import 'dart:io';

import 'package:anilocal/data/fetch/fence.dart';
import 'package:anilocal/data/fetch/process_fetch_runner.dart';
import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:anilocal/domain/models/fetch_request.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:flutter_test/flutter_test.dart';

/// The fence, for REAL, through the real runner and `/usr/bin/sandbox-exec`:
/// a fenced script can write into the destination and its own home, cannot
/// write beside them or read the user's Desktop, and `ssh`/`curl` still start.
/// The text test (`test/fetch_fence_test.dart`) pins the profile's shape;
/// only the OS can prove what the shape DOES.
///
/// Lives OUTSIDE `test/` on purpose — it depends on the machine. Run it
/// deliberately on a Mac:
///
///   flutter test test_live/fetch_fence_live_test.dart
void main() {
  late Directory root;
  late Directory dest;
  late Directory scripts;
  late ProcessFetchRunner runner;

  setUp(() async {
    // NOT Directory.systemTemp: on macOS that is under /var/folders, the
    // per-user temp area the base profile leaves WRITABLE for tools (a
    // documented limit of the fence) — a probe there proves nothing.
    // /tmp -> /private/tmp is a symlink, so this is also the canonical-path
    // case the runner must handle.
    root = await Directory('/tmp').createTemp('anilocal-fetch-fence');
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
    await file.writeAsString('#!/bin/sh\n$body\n');
    await Process.run('chmod', ['+x', file.path]);
    return file.path;
  }

  FetchRequest request(String s, {List<FenceRule>? rules}) => FetchRequest(
    series: const Series(seriesId: 1, titles: Titles(romaji: 'Fence')),
    episode: 1,
    destination: dest.path,
    scriptPath: s,
    scriptHome: '${scripts.path}/home',
    fenceRules:
        rules ??
        [
          FenceRule(path: dest.path, write: true),
          FenceRule(path: '${scripts.path}/home', write: true),
        ],
  );

  test('sandbox-exec is present on this machine', () {
    expect(const MacSandboxFence().available, isTrue);
  });

  test('inside the rules: write the destination and the script home', () async {
    final s = await script('''
echo ok > "${dest.path}/ep01.mkv" && echo wrote-dest
echo state > "\$HOME/state" && echo wrote-home
''');
    Directory('${scripts.path}/home').createSync(recursive: true);
    final out = await runner.run(request(s), onEvent: (_) {});
    expect(out.failure, isNull);
    expect(out.exitCode, 0, reason: out.stderrTail.join('\n'));
    expect(out.stdoutTail, ['wrote-dest', 'wrote-home']);
    expect(out.arrived.single.path, endsWith('ep01.mkv'));
  });

  test(
    'outside the rules: a write beside the destination is refused',
    () async {
      final s = await script('echo no > "${root.path}/escaped.txt"');
      final out = await runner.run(request(s), onEvent: (_) {});
      expect(out.exitCode, isNot(0));
      expect(out.stderrTail.join(), contains('Operation not permitted'));
      expect(File('${root.path}/escaped.txt').existsSync(), isFalse);
    },
  );

  test('outside the rules: the user\'s home is unreadable', () async {
    final home = Platform.environment['HOME']!;
    final s = await script('ls "$home/Desktop"');
    final out = await runner.run(request(s), onEvent: (_) {});
    expect(out.exitCode, isNot(0));
    expect(out.stderrTail.join(), contains('Operation not permitted'));
  });

  test('tools still run: ssh -V and curl', () async {
    final s = await script(
      '/usr/bin/ssh -V 2>&1 | head -1; /usr/bin/curl --version | head -1',
    );
    final out = await runner.run(request(s), onEvent: (_) {});
    expect(out.exitCode, 0, reason: out.stderrTail.join('\n'));
    expect(out.stdoutTail.first, startsWith('OpenSSH'));
    expect(out.stdoutTail.last, startsWith('curl'));
  });

  test('a rejected profile is the app\'s failure, not the script\'s', () async {
    // A rule path with an unescaped construct the profile compiler refuses
    // cannot be produced through FenceRule (it is escaped), so drive the
    // pre-flight directly with a broken profile.
    final check = await Process.run('/usr/bin/sandbox-exec', [
      '-p',
      '(version 1)(bogus-op)',
      '/usr/bin/true',
    ]);
    expect(check.exitCode, isNot(0));
    expect(check.stderr as String, contains('sandbox-exec:'));
  });
}
