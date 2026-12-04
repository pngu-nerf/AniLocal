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

/// The declarations in a script's header: comment lines of the form
/// `# anilocal: read <path>` or `# anilocal: write <path>`, read from the top
/// until the first line that is neither a comment nor blank, capped at
/// [kScriptHeaderMaxLines]. Nothing else in the file is ever interpreted.
List<ScriptPermission> parseScriptPermissions(String text) {
  final out = <ScriptPermission>[];
  var n = 0;
  for (final raw in text.split('\n')) {
    if (++n > kScriptHeaderMaxLines) break;
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    if (!line.startsWith('#')) break;
    final m = _declaration.firstMatch(line);
    if (m == null) continue;
    out.add(
      ScriptPermission(
        access: m.group(1) == 'write' ? ScriptAccess.write : ScriptAccess.read,
        path: m.group(2)!,
      ),
    );
  }
  return out;
}

final RegExp _modeDeclaration = RegExp(r'^#\s*anilocal:\s*mode\s+search\s*$');

/// Whether a script's header declares `# anilocal: mode search` — that it
/// understands being run with NO show and NO episode, in a terminal, to find
/// something itself (`docs/fetch-script.md`, "Search mode"). Read from the
/// same header lines as [parseScriptPermissions], under the same cap. A
/// script that does not say so is never run that way: the facts it would get
/// carry nulls an API-1 script was never promised.
bool parseScriptSearchMode(String text) {
  var n = 0;
  for (final raw in text.split('\n')) {
    if (++n > kScriptHeaderMaxLines) break;
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    if (!line.startsWith('#')) break;
    if (_modeDeclaration.hasMatch(line)) return true;
  }
  return false;
}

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
  });

  final String path;
  final String sha256;
  final String text;
  final List<ScriptPermission> permissions;
  final bool isExecutable;

  /// The header declares `# anilocal: mode search` ([parseScriptSearchMode]).
  final bool searchMode;

  @override
  List<Object?> get props => [
    path,
    sha256,
    text,
    permissions,
    isExecutable,
    searchMode,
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
