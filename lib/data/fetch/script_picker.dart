import 'package:file_selector/file_selector.dart';

/// The native file panel for choosing the Fetch script. Behind an interface
/// and supplied by the composition root, like the folder picker — the UI
/// never imports `file_selector`.
abstract interface class ScriptPicker {
  /// The chosen file's path, or null when the user cancelled.
  Future<String?> pickScript();
}

class FileSelectorScriptPicker implements ScriptPicker {
  const FileSelectorScriptPicker();

  @override
  Future<String?> pickScript() async {
    // No type groups: scripts are often extensionless, and the macOS panel
    // rejects a group that names only a label.
    final file = await openFile(confirmButtonText: 'Use this script');
    return file?.path;
  }
}
