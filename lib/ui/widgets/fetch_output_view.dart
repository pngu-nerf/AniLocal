import 'package:flutter/material.dart';

import '../theme/xp_tokens.dart';

/// The sentence shown wherever a script's output is: the output is the
/// script's, may hold anything it printed (a token in a verbose curl line),
/// and AniLocal keeps it nowhere.
const String kFetchOutputWarning =
    'This is your script\'s own output and may include passwords or tokens '
    'it printed. It is shown here only — never saved or logged.';

/// A script's bounded output tail, in a monospaced box, with the warning
/// above it. Used by Settings › Scripts › Last run and the fetch report so
/// the two cannot show the same lines two ways.
class FetchOutputView extends StatelessWidget {
  const FetchOutputView({
    super.key,
    required this.lines,
    this.partial = false,
    this.maxHeight = 160,
  });

  final List<String> lines;

  /// Earlier lines were dropped, or the pipes were cut off at exit.
  final bool partial;
  final double maxHeight;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        kFetchOutputWarning,
        style: TextStyle(color: Xp.warning, fontSize: Xp.fontSizeCaption),
      ),
      const SizedBox(height: 6),
      Container(
        width: double.infinity,
        constraints: BoxConstraints(maxHeight: maxHeight),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Xp.surfaceAlt,
          borderRadius: BorderRadius.circular(3),
        ),
        child: SingleChildScrollView(
          child: SelectableText(
            [
              if (partial) '… earlier lines not kept',
              if (lines.isEmpty) '(nothing printed)' else ...lines,
            ].join('\n'),
            style: const TextStyle(
              fontFamily: 'Menlo',
              fontFamilyFallback: ['Courier New', 'monospace'],
              fontSize: Xp.fontSizeCaption,
              color: Xp.text,
            ),
          ),
        ),
      ),
    ],
  );
}
