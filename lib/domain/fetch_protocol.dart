import 'package:equatable/equatable.dart';

/// The optional line protocol a Fetch script may speak on stdout. Every line
/// is UNTRUSTED text from a third-party program: it is matched by a fixed
/// prefix, capped in length, stripped of control characters, and shown as
/// plain text. Lines that do not match are ordinary output and go to the
/// bounded tail. Nothing here is ever written to the app log.
const String kFetchProtocolPrefix = 'anilocal: ';

/// A status line longer than this is cut.
const int kFetchStatusMaxChars = 120;

/// A reported path longer than this is ignored (it cannot be a real file).
const int kFetchPathMaxChars = 1024;

/// How many lines of stdout and of stderr are kept for the report.
const int kFetchTailLines = 60;

sealed class FetchEvent extends Equatable {
  const FetchEvent();
}

/// `anilocal: status <text>` — one line of what the script is doing.
class FetchStatusEvent extends FetchEvent {
  const FetchStatusEvent(this.text);
  final String text;
  @override
  List<Object?> get props => [text];
}

/// `anilocal: progress <0–100>`.
class FetchProgressEvent extends FetchEvent {
  const FetchProgressEvent(this.percent);
  final int percent;
  @override
  List<Object?> get props => [percent];
}

/// `anilocal: file <path>` — a file the script says it wrote. Information for
/// the report; the app trusts its own before/after listing, not this.
class FetchFileEvent extends FetchEvent {
  const FetchFileEvent(this.path);
  final String path;
  @override
  List<Object?> get props => [path];
}

/// `anilocal: log <path>` — the script's own log file, for a Reveal button.
class FetchLogEvent extends FetchEvent {
  const FetchLogEvent(this.path);
  final String path;
  @override
  List<Object?> get props => [path];
}

/// Parse one stdout line. Null when it is not a protocol line (or is a
/// malformed one — a bad line is ordinary output, never an error).
FetchEvent? parseProtocolLine(String line) {
  if (!line.startsWith(kFetchProtocolPrefix)) return null;
  final body = line.substring(kFetchProtocolPrefix.length);
  final space = body.indexOf(' ');
  final verb = space < 0 ? body : body.substring(0, space);
  final arg = _plain(space < 0 ? '' : body.substring(space + 1));
  if (arg.isEmpty) return null;
  switch (verb) {
    case 'status':
      return FetchStatusEvent(
        arg.length > kFetchStatusMaxChars
            ? arg.substring(0, kFetchStatusMaxChars)
            : arg,
      );
    case 'progress':
      final n = int.tryParse(arg);
      if (n == null) return null;
      return FetchProgressEvent(n.clamp(0, 100));
    case 'file':
      return arg.length > kFetchPathMaxChars ? null : FetchFileEvent(arg);
    case 'log':
      return arg.length > kFetchPathMaxChars ? null : FetchLogEvent(arg);
    default:
      return null;
  }
}

/// Trim, and drop control characters (a terminal escape in a status line
/// would otherwise reach a Text widget as garbage).
String _plain(String s) => s.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();

/// The last [max] lines of a stream, for the report. Remembers that it
/// dropped some so the view can say "…earlier lines not kept".
class BoundedTail {
  BoundedTail([this.max = kFetchTailLines]);

  final int max;
  final List<String> _lines = [];
  bool _truncated = false;

  void add(String line) {
    _lines.add(line);
    if (_lines.length > max) {
      _lines.removeAt(0);
      _truncated = true;
    }
  }

  List<String> get lines => List.unmodifiable(_lines);
  bool get truncated => _truncated;
}
