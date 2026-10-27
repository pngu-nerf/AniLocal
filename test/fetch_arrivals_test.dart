import 'package:anilocal/domain/fetch_arrivals.dart';
import 'package:flutter_test/flutter_test.dart';

/// The before/after diff of the destination folder around a fetch run. New
/// files are the script's (deletable from the report); pre-existing files it
/// touched are the user's (listed only).
void main() {
  FileSignature sig(int size, [int ms = 1]) => (size: size, modifiedMs: ms);

  test('new keys are arrivals, changed signatures are modifications', () {
    final before = {
      '/d/a.mkv': sig(10),
      '/d/b.mkv': sig(20),
      '/d/c.mkv': sig(30),
    };
    final after = {
      '/d/a.mkv': sig(10),
      '/d/b.mkv': sig(25, 2),
      '/d/c.mkv': sig(30),
      '/d/new.mkv': sig(99),
      '/d/notes.txt': sig(1),
    };
    final diff = diffArrivals(before, after);
    expect(diff.arrived.map((f) => f.path), ['/d/new.mkv', '/d/notes.txt']);
    expect(diff.modified.map((f) => f.path), ['/d/b.mkv']);
    expect(diff.arrived.first.sig.size, 99);
  });

  test('a removed file is neither', () {
    final diff = diffArrivals({'/d/a.mkv': sig(1)}, {});
    expect(diff.arrived, isEmpty);
    expect(diff.modified, isEmpty);
  });

  test('a changed time alone counts as modified', () {
    final diff = diffArrivals({'/d/a.mkv': sig(1, 1)}, {'/d/a.mkv': sig(1, 2)});
    expect(diff.modified, hasLength(1));
  });

  test('nothing changed, nothing reported; results are sorted by path', () {
    expect(diffArrivals({'/d/a': sig(1)}, {'/d/a': sig(1)}).arrived, isEmpty);
    final diff = diffArrivals({}, {
      '/d/z': sig(1),
      '/d/a': sig(1),
      '/d/m': sig(1),
    });
    expect(diff.arrived.map((f) => f.path), ['/d/a', '/d/m', '/d/z']);
  });
}
