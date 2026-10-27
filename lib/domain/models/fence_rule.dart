import 'package:equatable/equatable.dart';

/// One folder the fence lets a Fetch script see: read-only, or read and
/// write. The user sees and edits this list on Settings › Scripts; the OS
/// enforces it (where it can) regardless of what the script declares.
class FenceRule extends Equatable {
  const FenceRule({required this.path, required this.write});

  /// Absolute. Canonicalised by the fence before use, never here.
  final String path;
  final bool write;

  @override
  List<Object?> get props => [path, write];
}

/// The settings-string form: one rule per line, `rw:<path>` or `r:<path>`.
String encodeFenceRules(List<FenceRule> rules) =>
    [for (final r in rules) '${r.write ? 'rw' : 'r'}:${r.path}'].join('\n');

/// Inverse of [encodeFenceRules]; a malformed line is dropped, not an error.
List<FenceRule> decodeFenceRules(String encoded) => [
  for (final line in encoded.split('\n'))
    if (line.startsWith('rw:') && line.length > 3)
      FenceRule(path: line.substring(3), write: true)
    else if (line.startsWith('r:') && line.length > 2)
      FenceRule(path: line.substring(2), write: false),
];
