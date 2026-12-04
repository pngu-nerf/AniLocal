import 'dart:io';

import '../../domain/models/fence_rule.dart';

/// The OS restriction a Fetch script runs inside: a list of folders it may
/// read or write, enforced BEFORE the fact and blind to what it does there.
/// It is a write-and-read fence, not a sandbox — network stays open (that is
/// the feature), and system paths stay readable so tools run.
///
/// Platform seam, chosen at the composition root like the others: macOS has
/// a mechanism today; Linux's (Landlock) comes with its port; Windows has no
/// cheap equivalent and gets [NoFence], and the Settings row says so.
abstract interface class Fence {
  /// Whether this platform can fence at all (probed, not assumed).
  bool get available;

  /// Wrap a command so it runs inside [rules]. Rule paths must already be
  /// absolute and canonical (symlinks resolved, `/tmp` → `/private/tmp`).
  (String exe, List<String> args) wrap(
    String exe,
    List<String> args,
    List<FenceRule> rules,
  );

  /// A command that only compiles the fence and exits — run before the
  /// script so a rejected profile is reported as the app's failure, not the
  /// script's. Null when there is nothing to pre-flight.
  (String exe, List<String> args)? preflight(List<FenceRule> rules);
}

/// No restriction: the script runs as the user, unfenced.
class NoFence implements Fence {
  const NoFence();

  @override
  bool get available => false;

  @override
  (String, List<String>) wrap(
    String exe,
    List<String> args,
    List<FenceRule> rules,
  ) => (exe, args);

  @override
  (String, List<String>)? preflight(List<FenceRule> rules) => null;
}

/// macOS: `sandbox-exec` with a profile that denies file access outside the
/// rules. Deprecated by Apple for years and still shipped (verified on
/// macOS 27); [available] probes the binary so its disappearance is reported
/// honestly rather than assumed either way.
class MacSandboxFence implements Fence {
  const MacSandboxFence();

  static const String executable = '/usr/bin/sandbox-exec';

  @override
  bool get available => File(executable).existsSync();

  @override
  (String, List<String>) wrap(
    String exe,
    List<String> args,
    List<FenceRule> rules,
  ) => fenceCommand('macos', exe, args, sandboxProfile(rules));

  @override
  (String, List<String>)? preflight(List<FenceRule> rules) =>
      fenceCommand('macos', '/usr/bin/true', const [], sandboxProfile(rules));
}

/// The per-OS wrapping, pure (same shape as `Diagnostics.revealCommand`).
(String, List<String>) fenceCommand(
  String os,
  String exe,
  List<String> args,
  String profile,
) => switch (os) {
  'macos' => (MacSandboxFence.executable, ['-p', profile, exe, ...args]),
  _ => (exe, args),
};

/// The sandbox profile (SBPL) for [rules]. Proven on macOS 27.0.1: a write
/// inside a read-write rule succeeds; a write beside it, and a read of the
/// home folder, fail with "Operation not permitted"; `ssh` and `curl` run.
///
/// `(import "system.sb")` supplies the base process rights (a hand-written
/// list of them did not compile). Reads of the system trees keep interpreters
/// and tools working; writes are allowed only to `/dev/null`, ttys and the
/// per-user temp area, plus each read-write rule; ttys also get `ioctl`. The temp area is every
/// app's temp and cache, so this is a fence, not isolation —
/// `docs/fetch-script.md` says so.
///
/// Rule paths are quoted and escaped. Only ABSOLUTE rules are emitted: a
/// relative `subpath` compiles silently and matches nothing useful.
String sandboxProfile(List<FenceRule> rules) {
  final b = StringBuffer()
    ..writeln('(version 1)')
    ..writeln('(deny default)')
    ..writeln('(import "system.sb")')
    ..writeln('(allow process*)')
    ..writeln('(allow network*)')
    ..writeln('(allow file-read-metadata)')
    ..writeln(
      '(allow file-read* (subpath "/usr") (subpath "/bin") (subpath "/sbin") '
      '(subpath "/System") (subpath "/Library") (subpath "/private/etc") '
      '(subpath "/dev") (subpath "/private/var/db") '
      '(subpath "/private/var/folders") (subpath "/opt"))',
    )
    ..writeln(
      '(allow file-write* (literal "/dev/null") (regex #"^/dev/tty") '
      '(subpath "/private/var/folders"))',
    )
    // Terminal control on a tty, for search mode (the script is typed into):
    // without it `stty` fails with "TIOCGETD: Operation not permitted", so a
    // prompt cannot turn echo off or read a key. Proven in a pty on macOS 27;
    // reading a line and `isatty` already worked through the `/dev` rules.
    ..writeln('(allow file-ioctl (regex #"^/dev/tty"))');
  for (final r in rules) {
    if (!r.path.startsWith('/')) continue;
    final q = '(subpath "${sbplEscape(r.path)}")';
    b.writeln(
      r.write ? '(allow file-read* file-write* $q)' : '(allow file-read* $q)',
    );
  }
  return b.toString();
}

/// Escape a path for an SBPL string literal: backslashes and double quotes.
String sbplEscape(String path) =>
    path.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
