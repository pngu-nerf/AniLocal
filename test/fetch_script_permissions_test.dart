import 'package:anilocal/domain/fetch_script.dart';
import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a script's header may ASK for, and the allow-list a fresh approval
/// starts from. Nothing past the header is ever interpreted.
void main() {
  group('parseScriptPermissions', () {
    test('reads read/write declarations from the header comments', () {
      const script = '''
#!/bin/sh
# My NAS fetcher.
# anilocal: read /Volumes/NAS/anime
# anilocal: write /Users/me/Movies/incoming
#anilocal:read   /etc/hosts
set -e
# anilocal: write /  (too late: after the first code line)
''';
      expect(parseScriptPermissions(script), const [
        ScriptPermission(access: ScriptAccess.read, path: '/Volumes/NAS/anime'),
        ScriptPermission(
          access: ScriptAccess.write,
          path: '/Users/me/Movies/incoming',
        ),
        ScriptPermission(access: ScriptAccess.read, path: '/etc/hosts'),
      ]);
    });

    test('blank lines inside the header are fine; a code line ends it', () {
      const script =
          '#!/bin/sh\n\n# anilocal: read /a\n\necho hi\n# anilocal: read /b\n';
      expect(parseScriptPermissions(script).map((p) => p.path), ['/a']);
    });

    test('a tilde stays literal; the app expands nothing here', () {
      expect(
        parseScriptPermissions('# anilocal: read ~/.ssh\n').single.path,
        '~/.ssh',
      );
    });

    test('a verb other than read or write is not a declaration', () {
      expect(parseScriptPermissions('# anilocal: exec /bin/sh\n'), isEmpty);
    });

    test('only the first lines are read', () {
      final late =
          '${'# comment\n' * kScriptHeaderMaxLines}# anilocal: read /late\n';
      expect(parseScriptPermissions(late), isEmpty);
    });

    test('a non-script (PowerShell comments, say) declares nothing', () {
      expect(
        parseScriptPermissions('<# anilocal: read /x #>\nWrite-Host hi'),
        isEmpty,
      );
    });
  });

  group('parseScriptSearchMode', () {
    test('declared in the header, beside the permissions', () {
      const text =
          '#!/bin/sh\n# anilocal: read /nas\n# anilocal: mode search\nexit 0\n';
      expect(parseScriptSearchMode(text), isTrue);
      expect(parseScriptPermissions(text), hasLength(1));
    });

    test('not declared; another mode word; below the first code line', () {
      expect(parseScriptSearchMode('#!/bin/sh\nexit 0\n'), isFalse);
      expect(
        parseScriptSearchMode('#!/bin/sh\n# anilocal: mode batch\n'),
        isFalse,
      );
      expect(
        parseScriptSearchMode('#!/bin/sh\nexit 0\n# anilocal: mode search\n'),
        isFalse,
      );
    });

    test('only the first lines are read', () {
      final late =
          '${'# comment\n' * kScriptHeaderMaxLines}# anilocal: mode search\n';
      expect(parseScriptSearchMode(late), isFalse);
    });
  });

  group('parseScriptTerminal', () {
    test(
      '"# anilocal: terminal" in the header; independent of search mode',
      () {
        const text = '#!/bin/sh\n# anilocal: terminal\nexit 0\n';
        expect(parseScriptTerminal(text), isTrue);
        expect(parseScriptSearchMode(text), isFalse);
        expect(
          parseScriptTerminal('#!/bin/sh\n# anilocal: mode search\n'),
          isFalse,
        );
        expect(parseScriptTerminal('#!/bin/sh\nexit 0\n'), isFalse);
        expect(
          parseScriptTerminal('#!/bin/sh\n# anilocal: terminal please\n'),
          isFalse,
          reason: 'the line is exact',
        );
        expect(
          parseScriptTerminal('#!/bin/sh\nexit 0\n# anilocal: terminal\n'),
          isFalse,
          reason: 'below the first code line',
        );
      },
    );
  });

  group('defaultAllowList', () {
    test('destination and script home rw, other folders and ~/.ssh read', () {
      final rules = defaultAllowList(
        destination: '/Volumes/Local/anime',
        scriptHome:
            '/Users/me/Library/Application Support/anilocal/scripts/ab12',
        otherFolders: ['/Volumes/Local/anime', '/Volumes/NAS/anime'],
        realHome: '/Users/me',
      );
      expect(rules, const [
        FenceRule(path: '/Volumes/Local/anime', write: true),
        FenceRule(
          path: '/Users/me/Library/Application Support/anilocal/scripts/ab12',
          write: true,
        ),
        FenceRule(path: '/Volumes/NAS/anime', write: false),
        FenceRule(path: '/Users/me/.ssh', write: false),
      ]);
    });
  });

  group('encode / decode', () {
    test('round-trips, one rule per line', () {
      const rules = [
        FenceRule(path: '/a b', write: true),
        FenceRule(path: '/c:d', write: false),
      ];
      final text = encodeFenceRules(rules);
      expect(text, 'rw:/a b\nr:/c:d');
      expect(decodeFenceRules(text), rules);
    });

    test('a malformed line is dropped, not an error', () {
      expect(decodeFenceRules('rw:/ok\ngarbage\nr:\n'), const [
        FenceRule(path: '/ok', write: true),
      ]);
      expect(decodeFenceRules(''), isEmpty);
    });
  });
}
