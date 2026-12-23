import 'package:flutter/material.dart';

import '../../../domain/fetch_script.dart';
import '../../theme/xp_tokens.dart';
import '../../theme/xp_widgets.dart';
import '../../widgets/xp_dialog.dart';

/// The warning every approval shows. Plain, once, at the moment it matters.
const String kScriptWarning =
    'This is unverified third-party code. It runs as you, with everything '
    'you can do: it can read, change or delete files it is allowed to reach, '
    'and send anything it reads anywhere. AniLocal passes it facts and runs '
    'it; it does not inspect it. Read it before you approve it.';

/// Approve a Fetch script: the script's text read-only, what its header
/// ASKS for (shown as a request, never as a promise of what it does), the
/// warning, and a yes/no. Approving pins the script by its hash; a change to
/// the file drops it back here.
///
/// Its own dialog rather than `confirmAction`: that one renders a sentence,
/// and this has a script to show. Same shape — Cancel is the lit button.
Future<bool> showScriptApproval(
  BuildContext context,
  ScriptManifest manifest,
) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (ctx) => XpDialog(
      title: 'Run this script?',
      maxWidth: 580,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            kScriptWarning,
            style: TextStyle(color: Xp.warning, fontSize: Xp.fontSizeBody),
          ),
          const SizedBox(height: Xp.spaceM),
          const Text(
            'This script asks for:',
            style: TextStyle(
              color: Xp.text,
              fontSize: Xp.fontSizeBody,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          if (manifest.permissions.isEmpty &&
              !manifest.searchMode &&
              !manifest.terminal)
            const Text(
              'Nothing beyond the folders listed in Settings › Scripts.',
              style: TextStyle(color: Xp.textDim, fontSize: Xp.fontSizeBody),
            )
          else
            for (final p in manifest.permissions)
              Text(
                '•  ${p.access == ScriptAccess.write ? 'Read and write' : 'Read'}'
                '  ${p.path}',
                style: const TextStyle(
                  color: Xp.text,
                  fontSize: Xp.fontSizeBody,
                ),
              ),
          if (manifest.terminal)
            const Text(
              '•  A terminal: every fetch opens a terminal window it can '
              'ask you things in, instead of running silently.',
              style: TextStyle(color: Xp.text, fontSize: Xp.fontSizeBody),
            ),
          if (manifest.searchMode)
            const Text(
              '•  Search mode: the header gets a Script tab that runs it in '
              'a terminal window, where it can ask you what to find.',
              style: TextStyle(color: Xp.text, fontSize: Xp.fontSizeBody),
            ),
          const SizedBox(height: Xp.spaceM),
          Text(
            manifest.path,
            style: const TextStyle(
              color: Xp.textDim,
              fontSize: Xp.fontSizeCaption,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            height: 220,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Xp.surfaceAlt,
              borderRadius: BorderRadius.circular(3),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                manifest.text,
                style: const TextStyle(
                  fontFamily: 'Menlo',
                  fontFamilyFallback: ['Courier New', 'monospace'],
                  fontSize: Xp.fontSizeCaption,
                  color: Xp.text,
                ),
              ),
            ),
          ),
          if (!manifest.isExecutable) ...[
            const SizedBox(height: Xp.spaceS),
            const Text(
              'This file is not executable. On macOS and Linux run '
              '"chmod +x" on it, or Fetch will not be able to start it.',
              style: TextStyle(color: Xp.warning, fontSize: Xp.fontSizeCaption),
            ),
          ],
        ],
      ),
      actions: [
        XpButton(
          lit: true,
          label: 'Cancel',
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
        XpButton(
          label: 'Approve and pin',
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return answer ?? false;
}
