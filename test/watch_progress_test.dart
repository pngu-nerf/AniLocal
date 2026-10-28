import 'package:anilocal/domain/watch_progress.dart';
import 'package:anilocal/playback/playback_rules.dart';
import 'package:flutter_test/flutter_test.dart';

/// `hasResumePoint` is the ONE answer to "is this a place to come back to":
/// the card rule, Continue watching, the tile's resume line and the player's
/// start position all ask it, so they can never disagree.
void main() {
  const d = Duration(minutes: 24);
  test('zero is not progress', () {
    expect(hasResumePoint(Duration.zero, d), isFalse);
  });
  test('a mid-episode position is', () {
    expect(hasResumePoint(const Duration(minutes: 10), d), isTrue);
  });
  test('within five seconds of the end is finished, not progress', () {
    expect(hasResumePoint(d - const Duration(milliseconds: 33), d), isFalse);
    expect(hasResumePoint(d - kEndOfEpisodeTolerance, d), isFalse);
    expect(
      hasResumePoint(
        d - kEndOfEpisodeTolerance - const Duration(seconds: 1),
        d,
      ),
      isTrue,
    );
  });
  test('an unknown duration cannot be judged: any position counts', () {
    expect(hasResumePoint(const Duration(seconds: 3), Duration.zero), isTrue);
  });
  test('the player\'s completion tolerance is the same constant', () {
    expect(kCompletionTolerance, kEndOfEpisodeTolerance);
  });
}
