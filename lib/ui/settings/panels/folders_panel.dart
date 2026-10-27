import 'dart:async';

import 'package:flutter/material.dart';

import '../../../diagnostics/app_log.dart';
import '../../../domain/models/library_folder.dart';
import '../../access_recovery.dart';
import '../../metadata_failure_message.dart';
import '../../theme/xp_tokens.dart';
import '../../theme/xp_widgets.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/guarded.dart';
import '../../widgets/notices.dart';
import '../../widgets/xp_message.dart';
import '../../widgets/xp_reorderable_list.dart';
import '../settings_actions.dart';
import '../settings_model.dart';
import '../sources_actions.dart';

/// Folders: the watched library folders, in priority order.
///
/// This is the old standalone `FoldersScreen` rehoused in the settings window —
/// same repository calls, same drag-to-reorder, same add/remove. Nothing about
/// how order becomes play-priority moved or changed: `_onReorder` still calls
/// `reorderFolders`, which rewrites `library_folders.sortOrder`, and
/// `_logicalEpisodes` re-reads that on the next query. The page's header "Add"
/// action is the one thing that had to move — a dialog has no app header, so it
/// sits in the panel's own heading row.
class FoldersPanel extends StatefulWidget {
  const FoldersPanel({super.key, required this.sources, this.model});

  final SourcesActions sources;

  /// The window's settings, so removing the folder Fetch lands in clears that
  /// choice too (a destination that is no longer a library folder would be a
  /// place no scan looks). Null in the panel's own tests.
  final SettingsModel? model;

  @override
  State<FoldersPanel> createState() => _FoldersPanelState();
}

class _FoldersPanelState extends State<FoldersPanel> {
  // Held in state (not a FutureBuilder) so drag-reorder can update
  // optimistically. null = still loading.
  List<LibraryFolder>? _folders;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  /// Set when a load failed; rendered instead of the spinner. A throw here
  /// used to leave the spinner forever and the error unhandled.
  Object? _loadError;

  Future<void> _reload() => guarded(
    'folders list',
    () async {
      final folders = await widget.sources.repository.watchedFolders();
      if (mounted) {
        setState(() {
          _folders = folders;
          _loadError = null;
        });
      }
    },
    onError: (e) {
      if (mounted) setState(() => _loadError = e);
    },
  );

  void _sayWriteFailed(Object e) {
    if (!mounted) return;
    showWriteFailed(context, e);
    unawaited(_reload()); // show what IS stored, not what was attempted
  }

  Future<void> _add() async {
    final ({bool added, String? deniedLabel}) result;
    try {
      result = await widget.sources.onAddFolder();
    } catch (e, stack) {
      // A refused folder (already added, or nested with one that is) says
      // why; anything else says it did not take.
      AppLog.warn('Add folder refused or failed', error: e, stack: stack);
      if (!mounted) return;
      showNotice(context, userFacingMessage(e), duration: kNoticeMedium);
      return;
    }
    if (!mounted) return;
    if (result.deniedLabel != null) {
      await showAccessDeniedDialog(
        context,
        result.deniedLabel!,
        widget.sources.onOpenAccessSettings,
      );
    }
    if (result.added) await _reload();
  }

  /// Asks first. The body says exactly what `removeFolder` does — the folder's
  /// file rows go, shows left with no file go with them, and nothing else: no
  /// file on disk, no watch progress, no fix-match, no per-show choice.
  Future<void> _remove(LibraryFolder folder) async {
    final ok = await confirmAction(
      context,
      title: 'Remove this folder?',
      body:
          '${folder.path}\n\n'
          'Its files leave the library — nothing on disk is deleted or moved. '
          'Shows that live only in this folder disappear; their watch '
          'progress, fix-matches and per-show choices are kept and come back '
          'if you add the folder again and scan.',
      confirmLabel: 'Remove folder',
    );
    if (!ok || !mounted) return;
    await guarded('remove folder', () async {
      await widget.sources.repository.removeFolder(folder);
      if (widget.model?.fetch.destination == folder.path) {
        widget.model?.setFetchDestination(null);
      }
      await _reload();
    }, onError: _sayWriteFailed);
  }

  /// Drag committed: reorder optimistically, then persist the new priority.
  /// Folder order IS source priority, so this re-ranks the preferred default
  /// source for every Automatic multi-source episode (applied on next read).
  /// (onReorderItem hands back an already-adjusted newIndex — no manual -1.)
  Future<void> _onReorder(int oldIndex, int newIndex) async {
    final list = [...?_folders];
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    setState(() => _folders = list);
    await guarded(
      'reorder folders',
      () => widget.sources.repository.reorderFolders(list),
      onError: _sayWriteFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final folders = _folders;
    if (folders == null) {
      final error = _loadError;
      if (error != null) {
        return XpMessage(
          "Couldn't read the folder list. ${userFacingMessage(error)}",
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    // Add / Remove / reorder are OFF while a scan runs: the scan holds the
    // folder list it started with, so a folder added now would silently never
    // be walked and a removed one would be written back by the next batch.
    // OFF while a fetch runs too: the script is writing into one of these.
    return ValueListenableBuilder<bool>(
      valueListenable: widget.sources.scanning,
      builder: (context, scanning, _) => ValueListenableBuilder<bool>(
        valueListenable: widget.sources.fetching,
        // Folder health rides along: a row says "not connected" or "access
        // needed" from the same sets the library greys and banners from. The
        // one place folders are managed used to show them all alike.
        builder: (context, fetching, _) => ValueListenableBuilder<Set<String>>(
          valueListenable: widget.sources.missingFolderPaths,
          builder: (context, missing, _) =>
              ValueListenableBuilder<List<String>>(
                valueListenable: widget.sources.accessIssues,
                builder: (context, denied, _) => _body(
                  folders,
                  wait: waitTooltipFor(scanning: scanning, fetching: fetching),
                  missing: missing,
                  denied: denied.toSet(),
                ),
              ),
        ),
      ),
    );
  }

  String? _health(LibraryFolder f, Set<String> missing, Set<String> denied) {
    if (missing.contains(f.path)) return 'Not connected';
    final label = widget.sources.categoryLabelOf(f.path);
    if (label != null && denied.contains(label)) {
      return 'Access needed — $kFilesAndFoldersPath';
    }
    return null;
  }

  /// [wait] is the sentence a disabled control shows while a scan or a
  /// fetch runs, or null when the controls are free.
  Widget _body(
    List<LibraryFolder> folders, {
    required String? wait,
    required Set<String> missing,
    required Set<String> denied,
  }) {
    final busy = wait != null;
    if (folders.isEmpty) {
      return Center(
        child: XpButton(
          icon: Icons.add,
          label: 'Add a folder',
          tooltip: wait,
          onPressed: busy ? null : _add,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Drag to set priority. When an episode exists in more than one '
                'folder, the top one plays.',
                style: TextStyle(
                  color: Xp.textDim,
                  fontSize: Xp.fontSizeCaption,
                ),
              ),
            ),
            const SizedBox(width: 12),
            XpButton(
              dense: true,
              icon: Icons.create_new_folder_outlined,
              label: 'Add',
              tooltip: wait ?? 'Add folder',
              onPressed: busy ? null : _add,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: XpReorderableList<LibraryFolder>(
            items: folders,
            keyOf: (f) => f.path,
            titleOf: (f) => f.path,
            subtitleOf: (f) => _health(f, missing, denied),
            dimmed: (f) => _health(f, missing, denied) != null,
            firstCaption: 'Preferred folder',
            onReorder: _onReorder,
            enabled: !busy,
            trailingBuilder: (f) => XpButton(
              dense: true,
              icon: Icons.delete_outline,
              // The dialog carries the explanation; the tooltip names the act.
              tooltip: wait ?? 'Remove from library',
              onPressed: busy ? null : () => _remove(f),
            ),
          ),
        ),
      ],
    );
  }
}
