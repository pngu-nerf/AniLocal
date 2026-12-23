import 'package:equatable/equatable.dart';

import 'models/fence_rule.dart';

/// What a script's header may ASK for. The fence enforces the allow-list
/// whatever the script says; this is the request the user sees at approval
/// ("asks for", never "only does").
enum ScriptAccess { read, write }

class ScriptPermission extends Equatable {
  const ScriptPermission({required this.access, required this.path});

  final ScriptAccess access;

  /// As written in the script; `~` is NOT expanded here.
  final String path;

  @override
  List<Object?> get props => [access, path];
}

/// Only the first lines of a script are read for declarations.
const int kScriptHeaderMaxLines = 60;

final RegExp _declaration = RegExp(
  r'^#\s*anilocal:\s*(read|write)\s+(.+?)\s*$',
);

/// The comment lines of a script's header: from the top until the first line
/// that is neither a comment nor blank, capped at [kScriptHeaderMaxLines].
/// The ONE walk every declaration is read from; nothing else in the file is
/// ever interpreted.
Iterable<String> scriptHeaderLines(String text) sync* {
  var n = 0;
  for (final raw in text.split('\n')) {
    if (++n > kScriptHeaderMaxLines) break;
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    if (!line.startsWith('#')) break;
    yield line;
  }
}

/// The folder declarations in a script's header: comment lines of the form
/// `# anilocal: read <path>` or `# anilocal: write <path>`.
List<ScriptPermission> parseScriptPermissions(String text) => [
  for (final line in scriptHeaderLines(text))
    if (_declaration.firstMatch(line) case final m?)
      ScriptPermission(
        access: m.group(1) == 'write' ? ScriptAccess.write : ScriptAccess.read,
        path: m.group(2)!,
      ),
];

final RegExp _modeDeclaration = RegExp(r'^#\s*anilocal:\s*mode\s+search\s*$');
final RegExp _terminalDeclaration = RegExp(r'^#\s*anilocal:\s*terminal\s*$');

/// Whether a script's header declares `# anilocal: mode search` — that it
/// understands being run with NO show and NO episode, in a terminal, to find
/// something itself (`docs/fetch-script.md`, "Search mode"). A script that
/// does not say so is never run that way: the facts it would get carry nulls
/// an API-1 script was never promised.
bool parseScriptSearchMode(String text) =>
    scriptHeaderLines(text).any(_modeDeclaration.hasMatch);

/// Whether a script's header declares `# anilocal: terminal` — that its
/// ordinary per-episode runs (and its Test run) should happen in a terminal
/// window too, because it may need the keyboard. Such a run gives up the
/// live status line and the output tail (its output is the terminal's) for
/// the report file; a script that does not ask keeps the silent run.
bool parseScriptTerminal(String text) =>
    scriptHeaderLines(text).any(_terminalDeclaration.hasMatch);

/// What the app learned about a script file when it was chosen or is about
/// to run: its pinned hash, its text (shown read-only at approval), what it
/// asks for, and whether the OS will execute it.
class ScriptManifest extends Equatable {
  const ScriptManifest({
    required this.path,
    required this.sha256,
    required this.text,
    required this.permissions,
    required this.isExecutable,
    this.searchMode = false,
    this.terminal = false,
  });

  final String path;
  final String sha256;
  final String text;
  final List<ScriptPermission> permissions;
  final bool isExecutable;

  /// The header declares `# anilocal: mode search` ([parseScriptSearchMode]).
  final bool searchMode;

  /// The header declares `# anilocal: terminal` ([parseScriptTerminal]).
  final bool terminal;

  @override
  List<Object?> get props => [
    path,
    sha256,
    text,
    permissions,
    isExecutable,
    searchMode,
    terminal,
  ];
}

/// The allow-list a fresh approval starts from: the destination and the
/// script's own folder read-write, every other library folder read-only (so
/// a script can check what you have), and `~/.ssh` read-only (the NAS case).
/// The user edits it afterwards; declared permissions are added beside it.
List<FenceRule> defaultAllowList({
  required String destination,
  required String scriptHome,
  required Iterable<String> otherFolders,
  required String realHome,
}) => [
  FenceRule(path: destination, write: true),
  FenceRule(path: scriptHome, write: true),
  for (final f in otherFolders)
    if (f != destination) FenceRule(path: f, write: false),
  FenceRule(path: '$realHome/.ssh', write: false),
];
