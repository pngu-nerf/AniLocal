import 'package:anilocal/data/fetch/fence.dart';
import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:flutter_test/flutter_test.dart';

/// The fence's TEXT, pinned: the shape proven on macOS 27 (a write inside a
/// rule succeeds, outside it is refused, `ssh` and `curl` run). The live
/// behaviour is `test_live/fetch_fence_live_test.dart`.
void main() {
  group('sandboxProfile', () {
    test(
      'the base: deny by default, import the system profile, open network',
      () {
        final p = sandboxProfile(const []);
        expect(
          p,
          startsWith('(version 1)\n(deny default)\n(import "system.sb")\n'),
        );
        expect(p, contains('(allow process*)'));
        expect(p, contains('(allow network*)'));
        expect(p, contains('(allow file-read-metadata)'));
        expect(p, contains('(subpath "/usr")'));
        expect(p, contains('(subpath "/private/var/folders")'));
        expect(p, contains('(allow file-write* (literal "/dev/null")'));
        // Search mode types into the script: `stty` needs ioctl on the tty.
        expect(p, contains('(allow file-ioctl (regex #"^/dev/tty"))'));
      },
    );

    test('one subpath per rule, with the right verbs', () {
      final p = sandboxProfile(const [
        FenceRule(path: '/Volumes/Local/anime', write: true),
        FenceRule(path: '/Users/me/.ssh', write: false),
      ]);
      expect(
        p,
        contains(
          '(allow file-read* file-write* (subpath "/Volumes/Local/anime"))',
        ),
      );
      expect(p, contains('(allow file-read* (subpath "/Users/me/.ssh"))'));
      expect(
        p,
        isNot(contains('file-write* (subpath "/Users/me/.ssh")')),
        reason: 'a read rule never grants write',
      );
    });

    test('a quote or backslash in a path is escaped', () {
      final p = sandboxProfile(const [
        FenceRule(path: r'/Volumes/My "Anime"\stash', write: true),
      ]);
      expect(p, contains(r'(subpath "/Volumes/My \"Anime\"\\stash")'));
    });

    test(
      'a relative rule is not emitted (it would compile and match nothing)',
      () {
        final p = sandboxProfile(const [FenceRule(path: 'anime', write: true)]);
        expect(p, isNot(contains('"anime"')));
      },
    );
  });

  group('fenceCommand', () {
    test('macOS wraps in sandbox-exec; everywhere else passes through', () {
      // Records holding lists compare by identity, so the halves are checked.
      final mac = fenceCommand('macos', '/Users/me/fetch.sh', [
        '/tmp/facts.json',
      ], 'P');
      expect(mac.$1, '/usr/bin/sandbox-exec');
      expect(mac.$2, ['-p', 'P', '/Users/me/fetch.sh', '/tmp/facts.json']);
      final linux = fenceCommand('linux', '/home/me/fetch.sh', ['f'], 'P');
      expect(linux.$1, '/home/me/fetch.sh');
      expect(linux.$2, ['f']);
      final win = fenceCommand('windows', r'C:\f.ps1', ['f'], 'P');
      expect(win.$1, r'C:\f.ps1');
      expect(win.$2, ['f']);
    });
  });

  group('the fences', () {
    test('NoFence is unavailable and changes nothing', () {
      const f = NoFence();
      expect(f.available, isFalse);
      final w = f.wrap('x', ['a'], const []);
      expect(w.$1, 'x');
      expect(w.$2, ['a']);
      expect(f.preflight(const []), isNull);
    });

    test(
      'MacSandboxFence pre-flights the same profile against /usr/bin/true',
      () {
        const f = MacSandboxFence();
        const rules = [FenceRule(path: '/d', write: true)];
        final pre = f.preflight(rules)!;
        expect(pre.$1, MacSandboxFence.executable);
        expect(pre.$2.first, '-p');
        expect(pre.$2[1], sandboxProfile(rules));
        expect(pre.$2.last, '/usr/bin/true');
        final run = f.wrap('/s.sh', ['/facts'], rules);
        expect(
          run.$2[1],
          pre.$2[1],
          reason: 'the profile the script runs under',
        );
      },
    );
  });

  test('sbplEscape', () {
    expect(sbplEscape('plain'), 'plain');
    expect(sbplEscape(r'a\b'), r'a\\b');
    expect(sbplEscape('a"b'), r'a\"b');
  });
}
