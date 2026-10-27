import '../domain/models/fetch_settings.dart';

/// The one line the diagnostics report says about Fetch. Pure, so it is
/// tested, and deliberately SPARE: whether a script is set and approved, the
/// fence, the destination — never the script's path (that would name a file
/// in the user's home in every bug report) and never anything a script
/// printed. The destination is a library folder the report already lists,
/// and the report's home-redaction applies to it like every other path.
String fetchDiagnosticsLine(FetchSettings s, {required bool fenceAvailable}) {
  if (s.scriptPath == null) return 'fetch: no script';
  final hash = s.approvedHash;
  final approval = hash == null
      ? 'not approved'
      : 'approved ${hash.length > 8 ? hash.substring(0, 8) : hash}';
  final fence = !fenceAvailable
      ? 'fence unavailable'
      : s.fenceEnabled
      ? 'fence on'
      : 'fence off';
  return 'fetch: script set · $approval · $fence · '
      'destination ${s.destination ?? 'unset'} · '
      '${s.allowList.length} fence rule(s)';
}
