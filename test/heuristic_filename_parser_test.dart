import 'package:anilocal/data/scanner/heuristic_filename_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = HeuristicFilenameParser();

  group('HeuristicFilenameParser', () {
    test('standard SubsPlease release: group, title, episode', () {
      final p = parser.parse(
        '[SubsPlease] Sousou no Frieren - 01 (1080p) [F02D9AE6].mkv',
      );
      expect(p.releaseGroup, 'SubsPlease');
      expect(p.title, 'Sousou no Frieren');
      expect(p.episodeNumber, 1);
    });

    test('keeps numbers inside the title (dash is the episode signal)', () {
      final p = parser.parse(
        '[Erai-raws] Mob Psycho 100 III - 05 [1080p][Multiple Subtitle].mkv',
      );
      expect(p.releaseGroup, 'Erai-raws');
      expect(p.title, 'Mob Psycho 100 III');
      expect(p.episodeNumber, 5);
    });

    test('no group, internal hyphen in title stays intact', () {
      final p = parser.parse('Kaguya-sama wa Kokurasetai - 03.mkv');
      expect(p.releaseGroup, isNull);
      expect(p.title, 'Kaguya-sama wa Kokurasetai');
      expect(p.episodeNumber, 3);
    });

    test('dotted scene name with S00E00 + codec noise', () {
      final p = parser.parse('Show.Name.S02E05.1080p.WEB-DL.x264.mkv');
      expect(p.title, 'Show Name');
      expect(p.seasonNumber, 2);
      expect(p.episodeNumber, 5);
    });

    test('version suffix on episode', () {
      final p = parser.parse('[Group] Title Name - 12v2 [720p].mkv');
      expect(p.title, 'Title Name');
      expect(p.episodeNumber, 12);
    });

    test('three-digit episode', () {
      final p = parser.parse(
        '[HorribleSubs] Boku no Hero Academia - 88 [480p].mkv',
      );
      expect(p.title, 'Boku no Hero Academia');
      expect(p.episodeNumber, 88);
    });

    test('trailing bare number with following resolution noise', () {
      final p = parser.parse('One.Piece.1071.1080p.mkv');
      expect(p.title, 'One Piece');
      expect(p.episodeNumber, 1071);
    });

    test('movie with year: no episode, year is not mistaken for one', () {
      final p = parser.parse('[Group] Some Movie Title (2020) [BD 1080p].mkv');
      expect(p.title, 'Some Movie Title');
      expect(p.episodeNumber, isNull);
    });

    test('S01E12 with spaces around marker', () {
      final p = parser.parse('[Judas] Spy x Family - S01E12 [1080p].mkv');
      expect(p.title, 'Spy x Family');
      expect(p.seasonNumber, 1);
      expect(p.episodeNumber, 12);
    });

    test('title with punctuation preserved enough to search', () {
      final p = parser.parse('Bocchi the Rock! - 08.mkv');
      expect(p.title, 'Bocchi the Rock!');
      expect(p.episodeNumber, 8);
    });

    test('strips a known leading source prefix (AnimePahe)', () {
      final p = parser.parse(
        'AnimePahe_One_Punch_Man_-_01_BD_1080p_Kametsu.mp4',
      );
      expect(p.title, 'One Punch Man');
      expect(p.episodeNumber, 1);
    });

    test('loose language/audio words before the episode marker are noise', () {
      // The real name that shipped as "Gakkou no Kaidan Dub" — a query AniList
      // answers with nothing.
      final p = parser.parse(
        'AnimePahe_Gakkou_no_Kaidan_Eng_Dub_-_01_DVD_480p_Exiled-Destiny.mp4',
      );
      expect(p.title, 'Gakkou no Kaidan');
      expect(p.episodeNumber, 1);
    });

    test('"Dual Audio" drops both words', () {
      final p = parser.parse('[Group] Title Dual Audio - 03 [1080p].mkv');
      expect(p.title, 'Title');
      expect(p.episodeNumber, 3);
    });

    test('dotted "English.Dub" ahead of S01E02', () {
      final p = parser.parse('Show.Name.English.Dub.S01E02.mkv');
      expect(p.title, 'Show Name');
      expect(p.seasonNumber, 1);
      expect(p.episodeNumber, 2);
    });

    test('trailing language words after a bare episode number', () {
      // Rule (d) skips trailing noise, so the number is found and the words
      // never reach the title.
      final p = parser.parse('Title 01 English Dub.mkv');
      expect(p.title, 'Title');
      expect(p.episodeNumber, 1);
    });

    test('source prefix strip keeps season/qualifier text', () {
      final p = parser.parse(
        'AnimePahe_One_Punch_Man_2nd_Season_-_01_BD_1080p_EMBER.mp4',
      );
      expect(p.title, 'One Punch Man 2nd Season');
      expect(p.episodeNumber, 1);
    });

    // A name with no title of its own is read from its folder. Measured on a
    // real library: "Magical Explorer/3.mp4" … "10.mp4" were searched as "3",
    // "4", … and each landed on a different show with that digit in its name.
    group('a name that is only an episode', () {
      test('bare number: title from the folder, the number is the episode', () {
        final p = parser.parse('Magical Explorer/3.mp4');
        expect(p.title, 'Magical Explorer');
        expect(p.episodeNumber, 3);
        expect(p.rawName, '3.mp4');
      });

      test('bare number with trailing noise and a version', () {
        expect(parser.parse('Show Name/10 1080p.mp4').episodeNumber, 10);
        final p = parser.parse('Show Name/04v2.mkv');
        expect(p.title, 'Show Name');
        expect(p.episodeNumber, 4);
      });

      test(
        '"Episode 3" / "S01E03" keep their own episode, borrow the title',
        () {
          final a = parser.parse('Show Name/Episode 3.mkv');
          expect(a.title, 'Show Name');
          expect(a.episodeNumber, 3);
          final b = parser.parse('Show Name/S02E03.mkv');
          expect(b.title, 'Show Name');
          expect(b.seasonNumber, 2);
          expect(b.episodeNumber, 3);
        },
      );

      test('a season folder is stepped over and gives the season', () {
        final p = parser.parse('Show Name/Season 2/05.mkv');
        expect(p.title, 'Show Name');
        expect(p.seasonNumber, 2);
        expect(p.episodeNumber, 5);
      });

      test('the folder name is cleaned like a title, numbers kept', () {
        final a = parser.parse('[Group] Mob Psycho 100 (BD 1080p)/07.mkv');
        expect(a.title, 'Mob Psycho 100');
        expect(a.episodeNumber, 7);
        final b = parser.parse('Cyberpunk S1/02.mkv');
        expect(b.title, 'Cyberpunk');
        expect(b.seasonNumber, 1);
      });

      test('loose in the library root: read as before (no folder to ask)', () {
        final p = parser.parse('86.mkv');
        expect(p.title, '86');
        expect(p.episodeNumber, isNull);
      });
    });

    test(
      'a titled name ignores its folder — a mis-filed episode stays itself',
      () {
        final p = parser.parse('Magical Explorer/Cowboy Bebop - 05.mkv');
        expect(p.title, 'Cowboy Bebop');
        expect(p.episodeNumber, 5);
      },
    );
  });
}
