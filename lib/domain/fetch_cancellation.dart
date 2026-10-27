import 'dart:async';

/// A cancel signal the runner can AWAIT, not only poll: the process's exit is
/// raced against [whenCancelled], so Cancel acts the moment it is pressed
/// rather than at the next check.
class FetchCancellation {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  /// Completes once, on the first [cancel]; never with an error.
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}
