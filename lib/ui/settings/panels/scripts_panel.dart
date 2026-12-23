import 'dart:async';

import 'package:flutter/material.dart';

import '../../../diagnostics/diagnostics.dart';
import '../../../domain/fetch_script.dart';
import '../../../domain/models/fence_rule.dart';
import '../../../domain/models/fetch_report.dart';
import '../../../domain/models/fetch_request.dart';
import '../../../domain/models/fetch_state.dart';
import '../../../domain/models/library_folder.dart';
import '../../../domain/models/series.dart';
import '../../../domain/models/titles.dart';
import '../../fetch_control.dart';
import '../../metadata_failure_message.dart';
import '../../theme/xp_widgets.dart';
import '../../widgets/fetch_output_view.dart';
import '../../widgets/guarded.dart';
import '../../widgets/notices.dart';
import '../setting_row.dart';
import '../settings_actions.dart';
import '../settings_model.dart';
import 'script_approval_dialog.dart';

/// Scripts: what runs on your behalf. The Fetch script — chosen, approved
/// and pinned by hash — the folder it fetches into, the folders the fence
/// lets it see, and what its last run did.
///
/// Nothing here names a source. The app passes facts and runs the user's own
/// program; this tab is where the user says which program, and sees what it
/// printed — once, here, never in the log.
class ScriptsPanel extends StatefulWidget {
  const ScriptsPanel({super.key, required this.model, required this.actions});

  final SettingsModel model;
  final SettingsDialogActions actions;

  @override
  State<ScriptsPanel> createState() => _ScriptsPanelState();
}

class _ScriptsPanelState extends State<ScriptsPanel> {
  FetchActions get _fetch => widget.actions.fetch;
  FetchControl? get _control => _fetch.control;

  /// The library folders, for the destination choice. Null while loading.
  List<LibraryFolder>? _folders;

  /// The current script as inspected when this panel opened (or after an
  /// approval): its hash is compared with the approved one for the status.
  ScriptManifest? _manifest;
  Object? _inspectError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      guarded(
        'fetch folders',
        () async {
          final folders = await widget.actions.sources.repository
              .watchedFolders();
          if (mounted) setState(() => _folders = folders);
        },
        onError: (_) {
          if (mounted) setState(() => _folders = const []);
        },
      ),
    );
    unawaited(_inspectCurrent());
  }

  Future<void> _inspectCurrent() async {
    final path = widget.model.fetch.scriptPath;
    final runner = _control?.runner;
    if (path == null || runner == null) return;
    try {
      final m = await runner.inspectScript(path);
      if (mounted) {
        setState(() {
          _manifest = m;
          _inspectError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _inspectError = e);
    }
  }

  // --- The script -------------------------------------------------------

  String get _scriptStatus {
    final f = widget.model.fetch;
    if (f.scriptPath == null) return 'No script chosen.';
    if (_control == null) return 'Not available in this build.';
    if (_inspectError != null) {
      return "Can't read the script. ${userFacingMessage(_inspectError!)}";
    }
    final m = _manifest;
    if (m == null) return 'Checking…';
    if (f.approvedHash == null) return 'Not approved yet — review it.';
    if (m.sha256 != f.approvedHash) {
      return 'Changed since approval — review it before it can run.';
    }
    return m.isExecutable
        ? 'Approved and pinned.'
        : 'Approved — but the file is not executable (chmod +x).';
  }

  bool get _needsReview {
    final f = widget.model.fetch;
    return f.scriptPath != null &&
        (f.approvedHash == null || _manifest?.sha256 != f.approvedHash);
  }

  Future<void> _choose() async {
    final pick = _fetch.chooseScript;
    if (pick == null) return;
    final path = await pick();
    if (path == null || !mounted) return;
    await _approve(path);
  }

  /// Inspect, show, ask, pin. The allow-list starts from the defaults plus
  /// whatever the header asked for — all editable afterwards.
  Future<void> _approve(String path) async {
    final runner = _control?.runner;
    if (runner == null) return;
    setState(() => _busy = true);
    try {
      final ScriptManifest m;
      try {
        m = await runner.inspectScript(path);
      } catch (e) {
        if (mounted) showFailure(context, "Couldn't read the script.", e);
        return;
      }
      if (!mounted) return;
      final ok = await showScriptApproval(context, m);
      if (!ok || !mounted) return;
      final home = await runner.scriptHomeFor(m.sha256);
      final f = widget.model.fetch;
      final rules = <FenceRule>[
        ...defaultAllowList(
          destination: f.destination ?? '',
          scriptHome: home,
          otherFolders: [
            for (final x in _folders ?? const <LibraryFolder>[]) x.path,
          ],
          realHome: _fetch.realHome,
        ).where((r) => r.path.isNotEmpty),
        for (final p in m.permissions)
          FenceRule(
            path: _expandTilde(p.path),
            write: p.access == ScriptAccess.write,
          ),
      ];
      widget.model
        ..setFetchScript(path, approvedHash: m.sha256, searchMode: m.searchMode)
        ..setFetchAllowList(_dedupe(rules));
      setState(() {
        _manifest = m;
        _inspectError = null;
      });
      if (mounted) showNotice(context, 'Script approved and pinned.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _expandTilde(String p) =>
      p.startsWith('~/') ? '${_fetch.realHome}${p.substring(1)}' : p;

  /// Same path twice keeps the wider grant.
  static List<FenceRule> _dedupe(List<FenceRule> rules) {
    final byPath = <String, bool>{};
    for (final r in rules) {
      byPath[r.path] = (byPath[r.path] ?? false) || r.write;
    }
    return [
      for (final MapEntry(key: p, value: w) in byPath.entries)
        FenceRule(path: p, write: w),
    ];
  }

  void _removeScript() {
    widget.model
      ..setFetchScript(null)
      ..setFetchAllowList(const []);
    setState(() {
      _manifest = null;
      _inspectError = null;
    });
  }

  // --- Destination and the allow-list ---------------------------------

  void _setDestination(String path) {
    widget.model.setFetchDestination(path);
    // The destination is always writable by the script.
    final rules = widget.model.fetch.allowList;
    if (!rules.any((r) => r.path == path && r.write)) {
      widget.model.setFetchAllowList(
        _dedupe([...rules, FenceRule(path: path, write: true)]),
      );
    }
  }

  Future<void> _allowFolder() async {
    final pick = _fetch.chooseFolder;
    if (pick == null) return;
    final path = await pick();
    if (path == null || !mounted) return;
    widget.model.setFetchAllowList(
      _dedupe([
        ...widget.model.fetch.allowList,
        FenceRule(path: path, write: false),
      ]),
    );
  }

  void _toggleRule(FenceRule rule) => widget.model.setFetchAllowList([
    for (final r in widget.model.fetch.allowList)
      r.path == rule.path ? FenceRule(path: r.path, write: !r.write) : r,
  ]);

  void _removeRule(FenceRule rule) => widget.model.setFetchAllowList([
    for (final r in widget.model.fetch.allowList)
      if (r.path != rule.path) r,
  ]);

  // --- Test run ---------------------------------------------------------

  Future<void> _testRun() async {
    final control = _control;
    final f = widget.model.fetch;
    final path = f.scriptPath;
    final destination = f.destination;
    final hash = f.approvedHash;
    if (control == null ||
        path == null ||
        destination == null ||
        hash == null) {
      return;
    }
    final runner = control.runner;
    if (runner == null) return;
    await guarded(
      'fetch test run',
      () async {
        final request = FetchRequest(
          series: const Series(
            seriesId: 1,
            titles: Titles(romaji: 'Test Show', english: 'Test Show'),
            format: 'TV',
            episodeCount: 12,
          ),
          episode: 1,
          destination: destination,
          scriptPath: path,
          scriptHome: await runner.scriptHomeFor(hash),
          dryRun: true,
          fenceRules: f.allowList,
          fenceEnabled: f.fenceEnabled,
          // The same road a real fetch takes, or the test proves nothing.
          terminal: (await runner.inspectScript(path)).terminal,
        );
        final outcome = await control.start(request, seriesTitle: 'Test Show');
        if (!mounted) return;
        final why = outcome.failure;
        showNotice(
          context,
          why != null
              ? 'Test run could not start: $why.'
              : outcome.succeeded
              ? 'Test run finished — see Last run.'
              : 'Test run exited with ${outcome.exitCode} — see Last run.',
          problem: !outcome.succeeded,
          duration: kNoticeMedium,
        );
      },
      onError: (e) {
        if (mounted) showFailure(context, "Couldn't run the test.", e);
      },
    );
  }

  // --- Build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final f = widget.model.fetch;
    final control = _control;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.actions.scanning,
        _fetch.fetching,
        if (control != null) control.lastRun,
      ]),
      builder: (context, _) {
        final wait = waitTooltipFor(
          scanning: widget.actions.scanning.value,
          fetching: _fetch.fetching.value,
        );
        // Every control on this tab is inert while a fetch runs: the script,
        // destination and fence are what the RUNNING script was launched
        // with, and a change mid-run would describe a run that never
        // happened. (A scan locks only Test run — the rest is harmless then.)
        final locked = _fetch.fetching.value;
        final lockTip = locked ? kWaitForFetchTooltip : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsGroup(
              title: 'Fetch script',
              children: [
                SettingRow(
                  label: 'Script',
                  subtitle: f.scriptPath ?? 'None chosen',
                  info:
                      'Your own program, run once per episode with the facts '
                      'about it: titles, ids, the episode wanted and where to '
                      'put the file. Where the file comes from is entirely its '
                      'business — AniLocal names no source and runs nothing '
                      'unless you press Fetch.\n\n'
                      '$kScriptWarning\n\n'
                      'The script is pinned by its hash: if the file changes, '
                      'Fetch disappears until you review it again. '
                      'docs/fetch-script.md has the contract and one example.',
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (f.scriptPath != null)
                        XpButton(
                          dense: true,
                          icon: Icons.close,
                          tooltip: lockTip ?? 'Remove the script',
                          onPressed: _busy || locked ? null : _removeScript,
                        ),
                      const SizedBox(width: 6),
                      XpButton(
                        dense: true,
                        label: 'Choose…',
                        tooltip:
                            lockTip ??
                            (control == null
                                ? 'Not available in this build'
                                : _fetch.chooseScript == null
                                ? 'No file panel in this build'
                                : null),
                        onPressed:
                            _busy || locked || _fetch.chooseScript == null
                            ? null
                            : _choose,
                      ),
                    ],
                  ),
                ),
                SettingRow(
                  label: 'Status',
                  subtitle: _scriptStatus,
                  control: _needsReview && control != null && !_busy && !locked
                      ? XpButton(
                          dense: true,
                          label: 'Review…',
                          onPressed: () => _approve(f.scriptPath!),
                        )
                      : null,
                ),
              ],
            ),
            SettingsGroup(
              title: 'Fetch into',
              children: [
                SettingRow(
                  label: 'Destination',
                  subtitle:
                      lockTip ??
                      f.destination ??
                      'Choose the library folder fetched files land in.',
                  info:
                      'One of your library folders. The script is told this '
                      'path and the show\'s folder inside it; what it writes '
                      'there is found by the scan after the run. Nothing is '
                      'fetched until this is set.',
                ),
                if (_folders == null)
                  const SettingRow(label: 'Loading folders…')
                else if (_folders!.isEmpty)
                  const SettingRow(
                    label: 'No library folders yet',
                    subtitle: 'Add one under Folders first.',
                  )
                else
                  for (final folder in _folders!)
                    SettingRadio(
                      label: folder.path,
                      selected: folder.path == f.destination,
                      onSelected: locked
                          ? null
                          : () => _setDestination(folder.path),
                    ),
              ],
            ),
            SettingsGroup(
              title: 'Folders the script can see',
              children: [
                for (final rule in f.allowList)
                  SettingRow(
                    label: rule.path,
                    subtitle: rule.write ? 'Read and write' : 'Read only',
                    control: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        XpButton(
                          dense: true,
                          label: rule.write ? 'Read & write' : 'Read only',
                          tooltip:
                              lockTip ??
                              'Switch between read-only and read & write',
                          onPressed: locked ? null : () => _toggleRule(rule),
                        ),
                        const SizedBox(width: 6),
                        XpButton(
                          dense: true,
                          icon: Icons.close,
                          tooltip: lockTip ?? 'Remove this folder',
                          onPressed: locked ? null : () => _removeRule(rule),
                        ),
                      ],
                    ),
                  ),
                SettingRow(
                  label: f.allowList.isEmpty
                      ? 'No folders listed'
                      : 'Another folder',
                  subtitle: f.allowList.isEmpty
                      ? 'Approving a script fills this in with the defaults.'
                      : 'Add a folder the script may read.',
                  info:
                      'Defaults at approval: the destination and the script\'s '
                      'own folder (read and write), your other library folders '
                      'and ~/.ssh (read only). A script may ASK for more in its '
                      'header; the fence enforces this list whatever it asks.',
                  control: XpButton(
                    dense: true,
                    icon: Icons.create_new_folder_outlined,
                    label: 'Allow folder…',
                    tooltip: lockTip,
                    onPressed: locked || _fetch.chooseFolder == null
                        ? null
                        : _allowFolder,
                  ),
                ),
                SettingRow(
                  label: 'Fence',
                  subtitle: _fetch.fenceAvailable
                      ? 'The script can read and write only the folders above.'
                      : 'Not available on this platform — the script runs '
                            'unrestricted.',
                  info:
                      'An operating-system restriction applied before the fact '
                      'and blind to what the script does: a read or write '
                      'outside the list fails with "Operation not permitted". '
                      'Network stays open — that is the point of a fetch '
                      'script — and the system\'s temporary folders stay '
                      'writable so tools work. It is a fence, not isolation; '
                      'the warning at approval stands either way.',
                  control: _fetch.fenceAvailable
                      ? SettingSwitch(
                          value: f.fenceEnabled,
                          onChanged: locked
                              ? null
                              : widget.model.setFetchFenceEnabled,
                        )
                      : null,
                ),
                SettingRow(
                  label: 'Mute non-video warnings',
                  subtitle:
                      'Stop flagging files that are not video or subtitles.',
                  info:
                      'After a run the report lists everything that arrived in '
                      'the destination and flags, loudly, anything that is not '
                      'a video or a subtitle file. Turn this on if your script '
                      'legitimately drops other files there.',
                  control: SettingSwitch(
                    value: f.muteNonVideo,
                    onChanged: locked
                        ? null
                        : widget.model.setFetchMuteNonVideo,
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Last run',
              children: [
                SettingRow(
                  label: 'Test run',
                  subtitle:
                      wait ??
                      (f.isReady
                          ? 'Runs the script for a sample episode with '
                                'ANILOCAL_DRY_RUN=1.'
                          : 'Choose and approve a script and a destination first.'),
                  info:
                      'Everything a real fetch does except the fetching: the '
                      'facts for a made-up show, the fence, the output shown '
                      'below. The script is told it is a dry run and should '
                      'fetch nothing.',
                  control: XpButton(
                    dense: true,
                    icon: Icons.play_arrow,
                    label: 'Test run',
                    tooltip: wait,
                    onPressed: wait != null || !f.isReady || control == null
                        ? null
                        : _testRun,
                  ),
                ),
                ..._lastRunRows(control?.lastRun.value, control?.state.value),
              ],
            ),
          ],
        );
      },
    );
  }

  List<Widget> _lastRunRows(FetchReport? report, FetchState? state) {
    if (state is FetchRunning) {
      return [
        SettingRow(
          label: 'Running',
          subtitle:
              '${state.dryRun ? 'Test run' : 'Episode ${state.episode}'}'
              '${state.status == null ? '' : ' · ${state.status}'}'
              '${state.progress == null ? '' : ' · ${state.progress}%'}',
          control: XpButton(
            dense: true,
            icon: Icons.stop,
            label: state.cancelling ? 'Cancelling…' : 'Cancel',
            onPressed: state.cancelling ? null : _control?.cancel,
          ),
        ),
      ];
    }
    if (state is FetchSearching) {
      return [
        SettingRow(
          label: 'Running',
          subtitle: 'Script search, in a terminal window',
          control: XpButton(
            dense: true,
            icon: Icons.stop,
            label: state.cancelling ? 'Cancelling…' : 'Cancel',
            onPressed: state.cancelling ? null : _control?.cancel,
          ),
        ),
      ];
    }
    if (report == null) {
      return const [
        SettingRow(label: 'No run yet', subtitle: 'Nothing has been fetched.'),
      ];
    }
    final run = report.runs.last;
    final o = run.outcome;
    final what = o.failure != null
        ? 'Did not start: ${o.failure}.'
        : o.cancelled
        ? 'Cancelled.'
        : 'Exit ${o.exitCode} after ${o.duration.inSeconds}s.';
    return [
      SettingRow(
        label: run.label,
        subtitle:
            '$what ${o.arrived.length} file(s) arrived'
            '${o.modified.isEmpty ? '' : ', ${o.modified.length} changed'}.',
      ),
      for (final file in o.arrived)
        SettingRow(
          label: file.path.split('/').last,
          subtitle: file.isVideo ? file.path : 'Not a video — ${file.path}',
          control: XpButton(
            dense: true,
            icon: Icons.folder_open_outlined,
            label: 'Reveal',
            onPressed: () => fireAndForget(
              'reveal fetched file',
              () => Diagnostics.revealPath(file.path),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: FetchOutputView(
          lines: [...o.stdoutTail, ...o.stderrTail],
          partial: o.tailsPartial,
        ),
      ),
    ];
  }
}
