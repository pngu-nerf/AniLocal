import 'package:anilocal/domain/models/episode.dart';
import 'package:anilocal/domain/watch_order.dart';
import 'package:anilocal/ui/widgets/episode_action_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The words for a fetch that is running and one that is being cancelled:
/// the strip, the show page's button and the screen reader all say
/// "Cancelling" the moment Cancel is pressed, and nothing says "Fetching"
/// any more.
void main() {
  const target = Episode(number: 4, fileRef: '/x.mkv', anchoredNumber: 4);
  test('fetching, with and without progress', () {
    const a = EpisodeAction(verb: ActionVerb.fetching, episode: 4);
    expect(EpisodeActionLabel.short(a), 'Fetching…');
    expect(EpisodeActionLabel.long(a), 'Fetching Episode 4…');
    const b = EpisodeAction(
      verb: ActionVerb.fetching,
      episode: 4,
      progress: 40,
    );
    expect(EpisodeActionLabel.short(b), 'Fetching… 40%');
    expect(EpisodeActionLabel.long(b), 'Fetching Episode 4… 40%');
  });
  test('cancelling beats progress on every surface', () {
    const a = EpisodeAction(
      verb: ActionVerb.fetching,
      episode: 4,
      progress: 40,
      cancelling: true,
    );
    expect(EpisodeActionLabel.short(a), 'Cancelling…');
    expect(EpisodeActionLabel.long(a), 'Cancelling Episode 4…');
    expect(EpisodeActionLabel.semantics(a), 'Cancelling Episode 4');
  });
  test('a running fetch wears Stop and says a press cancels; once pressed, '
      'the hourglass', () {
    const a = EpisodeAction(verb: ActionVerb.fetching, episode: 4);
    expect(EpisodeActionLabel.iconFor(a), Icons.stop_circle_outlined);
    expect(
      EpisodeActionLabel.semantics(a),
      'Fetching Episode 4. Press to cancel',
    );
    const b = EpisodeAction(
      verb: ActionVerb.fetching,
      episode: 4,
      cancelling: true,
    );
    expect(EpisodeActionLabel.iconFor(b), Icons.hourglass_top);
  });
  test('the other verbs are untouched', () {
    const n = EpisodeAction(verb: ActionVerb.next, episode: 4, target: target);
    expect(EpisodeActionLabel.short(n), 'Next: Ep 4');
  });
}
