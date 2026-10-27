import 'package:anilocal/domain/fetch_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// The stdout protocol a Fetch script may speak. Every line is untrusted text
/// from a third-party program, so the parser's job is as much what it
/// REFUSES as what it accepts.
void main() {
  group('parseProtocolLine', () {
    test('status, progress, file and log lines', () {
      expect(
        parseProtocolLine('anilocal: status Connecting to the NAS'),
        const FetchStatusEvent('Connecting to the NAS'),
      );
      expect(
        parseProtocolLine('anilocal: progress 42'),
        const FetchProgressEvent(42),
      );
      expect(
        parseProtocolLine('anilocal: file /Volumes/Anime/Show/ep04.mkv'),
        const FetchFileEvent('/Volumes/Anime/Show/ep04.mkv'),
      );
      expect(
        parseProtocolLine('anilocal: log /tmp/fetch.log'),
        const FetchLogEvent('/tmp/fetch.log'),
      );
    });

    test('ordinary output is not a protocol line', () {
      expect(parseProtocolLine('Downloading 1 of 1'), isNull);
      expect(parseProtocolLine(''), isNull);
      expect(
        parseProtocolLine('ANILOCAL: status x'),
        isNull,
        reason: 'exact prefix',
      );
      expect(
        parseProtocolLine(' anilocal: status x'),
        isNull,
        reason: 'no leading space',
      );
    });

    test('an unknown verb or an empty argument is ordinary output', () {
      expect(parseProtocolLine('anilocal: delete /'), isNull);
      expect(parseProtocolLine('anilocal: status'), isNull);
      expect(parseProtocolLine('anilocal: status   '), isNull);
      expect(parseProtocolLine('anilocal:'), isNull);
    });

    test('progress is an integer, clamped to 0–100', () {
      expect(
        parseProtocolLine('anilocal: progress 250'),
        const FetchProgressEvent(100),
      );
      expect(
        parseProtocolLine('anilocal: progress -3'),
        const FetchProgressEvent(0),
      );
      expect(parseProtocolLine('anilocal: progress lots'), isNull);
      expect(parseProtocolLine('anilocal: progress 4.5'), isNull);
    });

    test('a status line is capped and stripped of control characters', () {
      final long = 'x' * 500;
      final e = parseProtocolLine('anilocal: status $long') as FetchStatusEvent;
      expect(e.text.length, kFetchStatusMaxChars);
      final esc =
          parseProtocolLine('anilocal: status \x1b[31mred\x1b[0m\ttab')
              as FetchStatusEvent;
      expect(esc.text, '[31mred[0mtab');
    });

    test('an absurdly long path is refused', () {
      final long = '/${'a' * kFetchPathMaxChars}';
      expect(parseProtocolLine('anilocal: file $long'), isNull);
      expect(parseProtocolLine('anilocal: log $long'), isNull);
    });
  });

  group('BoundedTail', () {
    test('keeps the LAST n lines and remembers it dropped some', () {
      final tail = BoundedTail(3);
      for (var i = 1; i <= 5; i++) {
        tail.add('line $i');
      }
      expect(tail.lines, ['line 3', 'line 4', 'line 5']);
      expect(tail.truncated, isTrue);
    });

    test('under the cap nothing is dropped', () {
      final tail = BoundedTail(3)
        ..add('a')
        ..add('b');
      expect(tail.lines, ['a', 'b']);
      expect(tail.truncated, isFalse);
    });

    test('the default cap is the report size', () {
      expect(BoundedTail().max, kFetchTailLines);
    });
  });
}
