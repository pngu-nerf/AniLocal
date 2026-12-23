import 'fetch_cancellation.dart';
import 'fetch_protocol.dart';
import 'fetch_script.dart';
import 'models/fetch_outcome.dart';
import 'models/fetch_request.dart';

/// Runs the user's Fetch script. The ONE seam between the app and a third-
/// party program: the UI only ever sees this interface and the domain models
/// around it; the process, the fence and the folder listing live in
/// `lib/data/fetch`. Not a repository (it reads no cache), so it does not
/// live under `repositories/`.
abstract interface class FetchRunner {
  /// Read a script file: its hash (the pin), its text (shown read-only at
  /// approval), what its header asks for, and whether it is executable.
  Future<ScriptManifest> inspectScript(String path);

  /// The folder the app gives a script with this hash for its own logs and
  /// state — also its HOME and TMPDIR while it runs. Created on demand.
  Future<String> scriptHomeFor(String sha256);

  /// Whether this platform can run a script in SEARCH mode — in a terminal
  /// window the user types into. False and the header's Script tab is absent.
  bool get supportsTerminal;

  /// Run the script once, for one episode. Protocol lines reach [onEvent] as
  /// they arrive; everything else is bounded into the outcome's tails. A
  /// [FetchRequest.search] runs in a terminal window instead, with no show
  /// named: its output is the terminal's, so no event and no tail. Never
  /// throws for anything the script does — a script that cannot start is an
  /// outcome with [FetchOutcome.failure] set.
  Future<FetchOutcome> run(
    FetchRequest request, {
    required void Function(FetchEvent event) onEvent,
    FetchCancellation? cancellation,
  });

  /// Stop a running script now (the quit hook). Returns promptly — within a
  /// second — whether or not the script has exited.
  Future<void> terminate();
}
