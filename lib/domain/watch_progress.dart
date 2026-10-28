/// How close to the end a saved position may sit and still be a place to
/// come back to — and, for the player, how close to the duration a
/// "completed" must land to be the episode ENDING rather than the stream
/// dying. One tolerance for one idea: within five seconds of the end IS the
/// end (an outro seek stops 750 ms short; a VBR duration estimate can be a
/// second off).
const Duration kEndOfEpisodeTolerance = Duration(seconds: 5);

/// Whether a saved [position] in an episode of [duration] is progress worth
/// resuming. False at zero, and false within [kEndOfEpisodeTolerance] of the
/// end: a position left at the credits — an episode marked unwatched by hand
/// and then played out, a scrub to the end — is a finished episode, not a
/// place to pick up. ONE predicate, so the card says Next (not Continue), the
/// Continue watching list leaves it out, the tile shows no resume line and
/// the player starts over instead of landing in the last second — never one
/// of those without the others. An unknown (zero) duration cannot be judged,
/// so any positive position counts.
bool hasResumePoint(Duration position, Duration duration) {
  if (position <= Duration.zero) return false;
  if (duration <= Duration.zero) return true;
  return duration - position > kEndOfEpisodeTolerance;
}
