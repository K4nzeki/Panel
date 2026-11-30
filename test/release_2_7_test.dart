import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/services/sources/reader_source.dart';
import 'package:panel/utils/fuzzy.dart';

void main() {
  group('FuzzySearch & genre/tag matching', () {
    test('matches titles with typos and case differences', () {
      expect(FuzzySearch.matchesAny('bersrk', ['Berserk']), isTrue);
      expect(FuzzySearch.matchesAny('onepiece', ['One Piece']), isTrue);
      expect(FuzzySearch.matchesAny('slime', ['That Time I Got Reincarnated as a Slime']), isTrue);
      expect(FuzzySearch.matchesAny('xyz123', ['Berserk']), isFalse);
    });

    test('resolves genre/tag queries including typos and shorthand', () {
      expect(FuzzySearch.matchGenreTag('aciton'), 'Action');
      expect(FuzzySearch.matchGenreTag('romnce'), 'Romance');
      expect(FuzzySearch.matchGenreTag('sol'), 'Slice of Life');
      expect(FuzzySearch.matchGenreTag('doujin'), 'Doujinshi');
      expect(FuzzySearch.matchGenreTag('scifi'), 'Sci-Fi');
    });
  });

  group('BrowseSort & reading mode defaults', () {
    test('BrowseSort defaults to Latest first', () {
      expect(BrowseSort.values.first, BrowseSort.latest);
      expect(BrowseSort.latest.label, 'Latest');
    });

    test('doujinshi and artist categories default to Right-to-Left', () {
      expect(defaultReadingMode('Doujinshi'), ReadingMode.pagedRtl);
      expect(defaultReadingMode(null, sourceName: 'ArtistCG Gallery'),
          ReadingMode.pagedRtl);
      expect(defaultReadingMode(null, tags: ['Doujin']), ReadingMode.pagedRtl);
      expect(defaultReadingMode('Comic'), ReadingMode.pagedLtr);
      expect(defaultReadingMode('Manhwa'), ReadingMode.longStrip);
    });
  });

  group('Reread accounting on reset to 0', () {
    test('withChapterAccounting banks chapters when reread increments on reset', () {
      const before = Entry(
        id: '1',
        title: 'Test',
        type: EntryType.manga,
        status: EntryStatus.finished,
        chapter: 50,
        reread: 0,
      );
      final after = before.copyWith(
        chapter: 0,
        reread: 1,
        status: EntryStatus.reading,
      );
      final accounted = withChapterAccounting(before, after);
      expect(accounted.chaptersBanked, 50);
      expect(accounted.chaptersCounted, 50);
    });
  });
}
