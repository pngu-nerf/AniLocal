import 'package:anilocal/diagnostics/fetch_diagnostics.dart';
import 'package:anilocal/domain/models/fence_rule.dart';
import 'package:anilocal/domain/models/fetch_settings.dart';
import 'package:flutter_test/flutter_test.dart';

/// The one line the diagnostics report says about Fetch — spare on purpose:
/// never the script's path, only whether one is set and approved.
void main() {
  test('no script', () {
    expect(
      fetchDiagnosticsLine(FetchSettings.defaults, fenceAvailable: true),
      'fetch: no script',
    );
  });

  test('set and approved: hash prefix, fence, destination, rule count — '
      'and NEVER the script path', () {
    const s = FetchSettings(
      scriptPath: '/Users/me/secret-place/fetch.sh',
      approvedHash: 'abcdef0123456789abcdef',
      destination: '/Volumes/Local/anime',
      allowList: [FenceRule(path: '/Volumes/Local/anime', write: true)],
    );
    final line = fetchDiagnosticsLine(s, fenceAvailable: true);
    expect(
      line,
      'fetch: script set · approved abcdef01 · fence on · '
      'destination /Volumes/Local/anime · 1 fence rule(s)',
    );
    expect(line, isNot(contains('secret-place')));
    expect(line, isNot(contains('fetch.sh')));
  });

  test('chosen but not approved; fence off; fence unavailable', () {
    const s = FetchSettings(scriptPath: '/s', fenceEnabled: false);
    expect(
      fetchDiagnosticsLine(s, fenceAvailable: true),
      contains('not approved · fence off · destination unset'),
    );
    expect(
      fetchDiagnosticsLine(s, fenceAvailable: false),
      contains('fence unavailable'),
    );
  });
}
