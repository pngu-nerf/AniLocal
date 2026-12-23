import 'dart:async';

import 'package:anilocal/domain/fetch_cancellation.dart';
import 'package:anilocal/domain/fetch_protocol.dart';
import 'package:anilocal/domain/fetch_runner.dart';
import 'package:anilocal/domain/fetch_script.dart';
import 'package:anilocal/domain/models/fetch_outcome.dart';
import 'package:anilocal/domain/models/fetch_request.dart';

/// A scripted [FetchRunner]: answers `inspectScript` from [manifests], runs
/// with the events and outcome a test queued, records every request, and can
/// be held open with [gate] so a test can observe the running state, Cancel
/// and the quit hook.
class FakeFetchRunner implements FetchRunner {
  FakeFetchRunner({
    this.manifests = const {},
    this.home = '/tmp/scripts',
    this.supportsTerminal = true,
  });

  @override
  final bool supportsTerminal;

  /// What `inspectScript` returns per path; a path not here throws like a
  /// missing file would.
  final Map<String, ScriptManifest> manifests;
  final String home;

  /// Every request `run` received, in order.
  final List<FetchRequest> requests = [];

  /// Events to emit before completing, and the outcome to complete with.
  List<FetchEvent> events = const [];
  FetchOutcome? outcome;

  /// When set, `run` waits on it after emitting [events] — the test decides
  /// when the "script" finishes (or cancels it first).
  Completer<void>? gate;

  int terminated = 0;
  bool get running => _running;
  bool _running = false;

  FetchOutcome _defaultOutcome() => FetchOutcome(
    startedAt: DateTime(2026, 10, 26),
    duration: const Duration(seconds: 1),
    exitCode: 0,
  );

  @override
  Future<ScriptManifest> inspectScript(String path) async {
    final m = manifests[path];
    if (m == null) throw const FileSystemExceptionLike('missing');
    return m;
  }

  @override
  Future<String> scriptHomeFor(String sha256) async =>
      '$home/${sha256.length > 16 ? sha256.substring(0, 16) : sha256}';

  @override
  Future<FetchOutcome> run(
    FetchRequest request, {
    required void Function(FetchEvent event) onEvent,
    FetchCancellation? cancellation,
  }) async {
    requests.add(request);
    _running = true;
    try {
      for (final e in events) {
        onEvent(e);
      }
      final g = gate;
      if (g != null) {
        await Future.any([
          g.future,
          if (cancellation != null) cancellation.whenCancelled,
        ]);
        if (cancellation?.isCancelled ?? false) {
          return FetchOutcome(
            startedAt: DateTime(2026, 10, 26),
            duration: const Duration(seconds: 1),
            exitCode: -15,
            cancelled: true,
          );
        }
      }
      return outcome ?? _defaultOutcome();
    } finally {
      _running = false;
    }
  }

  @override
  Future<void> terminate() async {
    terminated++;
    gate?.complete();
  }
}

/// `inspectScript` on a path the fake does not know. Named so a test reads
/// the failure for what it stands in for.
class FileSystemExceptionLike implements Exception {
  const FileSystemExceptionLike(this.message);
  final String message;
  @override
  String toString() => 'FileSystemExceptionLike: $message';
}
