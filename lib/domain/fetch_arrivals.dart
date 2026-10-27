/// A file's identity fingerprint: what a listing compares to decide whether
/// the bytes changed. Plain values, so it crosses an isolate boundary. The
/// scanner's `FileSig` is this same type.
typedef FileSignature = ({int size, int modifiedMs});

/// One entry of a before/after diff.
typedef ListedFile = ({String path, FileSignature sig});

/// What changed in a folder between two listings taken around a fetch run.
///
/// ARRIVED = paths that did not exist before. MODIFIED = paths that existed
/// and whose fingerprint changed. They are kept apart on purpose: an arrival
/// is the script's and may be deleted from the report; a pre-existing file
/// the script rewrote is the user's and is only listed.
({List<ListedFile> arrived, List<ListedFile> modified}) diffArrivals(
  Map<String, FileSignature> before,
  Map<String, FileSignature> after,
) {
  final arrived = <ListedFile>[];
  final modified = <ListedFile>[];
  for (final MapEntry(key: path, value: sig) in after.entries) {
    final was = before[path];
    if (was == null) {
      arrived.add((path: path, sig: sig));
    } else if (was != sig) {
      modified.add((path: path, sig: sig));
    }
  }
  int byPath(ListedFile a, ListedFile b) => a.path.compareTo(b.path);
  arrived.sort(byPath);
  modified.sort(byPath);
  return (arrived: arrived, modified: modified);
}
